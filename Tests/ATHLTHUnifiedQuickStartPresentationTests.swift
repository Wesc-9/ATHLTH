import XCTest
@testable import ATHLTH

final class ATHLTHUnifiedQuickStartPresentationTests: XCTestCase {
    func testSportsDisciplineRemainsOpenAndSurvivesJournalEncoding() throws {
        let config = CustomQuickWorkoutConfiguration.openTimed(activity: .sports, sportCategory: .padel)
        XCTAssertEqual(config.sportCategory, .padel)
        XCTAssertEqual(config.method, .open)
        let record = try XCTUnwrap(CustomQuickWorkoutRecord.make(
            configuration: config, recordedAt: Date(), durationSeconds: 60,
            distanceKilometers: nil, perceivedEffort: nil, notes: nil, evidence: .phoneTimer
        ))
        let decoded = try JSONDecoder().decode(CustomQuickWorkoutRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.sportCategory, .padel)
        XCTAssertNil(CustomQuickWorkoutConfiguration.openTimed(activity: .other, sportCategory: .padel).sportCategory)
    }

    func testRemoteSportIdentityRequiresMatchingAccountActivityAndFreshness() {
        let owner = UUID()
        let now = Date()
        let identity = WatchRemoteLaunchIdentity(requestID: UUID(), kind: .other, issuedAt: now, sportCategory: .football, sportOwnerID: owner)
        XCTAssertEqual(identity.selectedSport(owner: owner, isSports: true, at: now), .football)
        XCTAssertNil(identity.selectedSport(owner: UUID(), isSports: true, at: now))
        XCTAssertNil(identity.selectedSport(owner: owner, isSports: false, at: now))
        XCTAssertNil(identity.selectedSport(owner: owner, isSports: true, at: now.addingTimeInterval(60)))
    }

    @MainActor
    func testStudioTrainFeaturedActivitiesMatchApprovedOrder() {
        let featured = ATHLTHStudioTrainLandingView.featuredActivities
        XCTAssertEqual(featured.map(\.rawValue), ["walking", "running", "strength"])
        XCTAssertTrue(featured.allSatisfy(\.isAvailable))
    }

    func testUnclassifiedSharedWorkoutUsesUniversalActivityActions() {
        XCTAssertTrue(ATHLTHStudioContentPolicy.usesActivityActions(nil))
        XCTAssertTrue(ATHLTHStudioContentPolicy.allowsMixedPlannedContent(planned: true, activity: nil))
        XCTAssertFalse(ATHLTHStudioContentPolicy.allowsMixedPlannedContent(planned: false, activity: nil))
        XCTAssertTrue(ATHLTHStudioContentPolicy.usesActivityActions(.running))
        XCTAssertTrue(ATHLTHStudioContentPolicy.usesActivityActions(.walking))
        XCTAssertTrue(ATHLTHStudioContentPolicy.usesActivityActions(.strength))
        XCTAssertFalse(ATHLTHStudioContentPolicy.allowsMixedPlannedContent(planned: true, activity: .cycling))
    }

    func testDedicatedFormatPickerDoesNotRestoreAsGeneralAddMenu() {
        XCTAssertFalse(ATHLTHBlockPickerPage.all.formatsOnly)
        XCTAssertTrue(ATHLTHBlockPickerPage.formats.formatsOnly)
        XCTAssertTrue(ATHLTHBlockPickerPage.intervalPresets.formatsOnly)
        for page in [ATHLTHBlockPickerPage.all, .formats, .intervalPresets] {
            XCTAssertEqual(ATHLTHBlockPickerPage(rawValue: page.rawValue), page)
        }
    }

    func testFormatCatalogueRoutesExactGroupAndPhase() {
        let formats = ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: true)
        XCTAssertEqual(formats.count, 6)
        XCTAssertEqual(Set(formats), Set<WorkoutBlockGroupKind>([.intervals, .superset, .circuit, .emom, .amrap, .dropSet]))
        XCTAssertEqual(formats.map(\.title), formats.map(\.title).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        })
        XCTAssertEqual(ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: false), [.intervals])
        for kind in formats {
            switch ATHLTHWorkoutFormatCatalogue.action(kind, phase: .main) {
            case let .chooseFormat(phase, selected):
                XCTAssertEqual(phase, .main)
                XCTAssertEqual(selected, kind)
            default: XCTFail("Wrong format action")
            }
        }
    }

    func testActivityTypeChoicesAreSharedAcrossBasicAndAdvanced() {
        XCTAssertEqual(ATHLTHQuickStartActivity.running.types,
                       [.free, .route, .workout, .exercises])
        XCTAssertEqual(ATHLTHQuickStartActivity.walking.types,
                       [.free, .route, .exercises])
        XCTAssertEqual(ATHLTHQuickStartActivity.strength.types,
                       [.free, .workout, .exercises])
    }

    func testSimpleOnlyOffersOptionalContentAndKeepsFreeAsDefault() {
        XCTAssertEqual(ATHLTHQuickStartActivity.running.simpleContentTypes,
                       [.route, .workout, .exercises])
        XCTAssertEqual(ATHLTHQuickStartActivity.walking.simpleContentTypes, [.route, .exercises])
        XCTAssertEqual(ATHLTHQuickStartActivity.strength.simpleContentTypes,
                       [.workout, .exercises])
        for activity in [ATHLTHQuickStartActivity.running, .walking, .strength] {
            XCTAssertEqual(activity.types.first, .free)
            XCTAssertFalse(activity.simpleContentTypes.contains(.free))
        }
    }

    func testSimpleActiveFeaturesExcludeUnavailableTools() {
        XCTAssertEqual(ATHLTHQuickStartActivity.strength.activeSimpleTools(
            configured: [.guidance, .companion, .equipment, .iPad],
            registeredIPad: false, showOnIPad: true),
            [.guidance, .equipment])
        XCTAssertEqual(ATHLTHQuickStartActivity.walking.activeSimpleTools(
            configured: [.spotify], registeredIPad: true, showOnIPad: true),
            [.spotify, .iPad])
        XCTAssertTrue(ATHLTHQuickStartActivity.running.activeSimpleTools(
            configured: [], registeredIPad: true, showOnIPad: false).isEmpty)
    }

    func testWatchPreparedPresentationIsOptionalAndSurvivesTransfer() throws {
        let owner = UUID()
        var workout = WatchPreparedWorkoutTransfer(
            id: UUID(), title: "Walk", summary: "", kind: .walking,
            routeID: nil, runningWorkout: nil, audioCoach: nil,
            updatedAt: Date(), ownerID: owner)
        for simple in [true, false] {
            workout.simplePresentation = simple
            let data = try JSONEncoder().encode(workout)
            let decoded = try JSONDecoder().decode(WatchPreparedWorkoutTransfer.self, from: data)
            XCTAssertEqual(decoded.simplePresentation, simple)
            XCTAssertEqual(decoded.id, workout.id)
            XCTAssertEqual(decoded.ownerID, owner)
        }
        let data = try JSONEncoder().encode(workout)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "simplePresentation")
        let decoded = try JSONDecoder().decode(WatchPreparedWorkoutTransfer.self,
            from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(decoded.simplePresentation)
        XCTAssertEqual(decoded.id, workout.id)
    }

    func testRouteCanBeSeededInAnyRunningPhase() {
        let routeID = UUID()
        for phase in [WorkoutPhaseKind.warmup, .main, .cooldown] {
            let block = ATHLTHQuickRunTimelineAdapter.routeBlock(
                routeID: routeID, title: "Route", distanceMeters: 4000, phase: phase)
            XCTAssertEqual(block.routeID, routeID)
            XCTAssertEqual(block.resolvedPhase, phase)
            XCTAssertEqual(block.distanceMeters, 4000)
            XCTAssertEqual(block.cardioActivity, .running)
            XCTAssertEqual(block.isIndoor, false)
        }
    }

    func testRunningExerciseRecipePreservesWorkAndRecovery() {
        var run = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Interval",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 240, targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main)
        run.cardioActivity = .running
        let rest = WorkoutTemplateBlock(sequence: 2, kind: .rest, title: "Recovery",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 120, targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main)
        let workout = ATHLTHQuickRunTimelineAdapter.exerciseWorkout(
            from: [run, rest], environment: .treadmill)
        XCTAssertEqual(workout.resolvedWorkoutBlocks.map(\.kind), [.run, .rest])
        XCTAssertEqual(workout.resolvedWorkoutBlocks.map(\.durationSeconds), [240, 120])
        XCTAssertEqual(workout.resolvedWorkoutBlocks.first?.isIndoor, true)
        XCTAssertNil(ATHLTHQuickRunTimelineAdapter.validationError(for: workout))
    }

    func testCustomWalkingPayloadRetainsOrderedPhases() {
        let routeID = UUID()
        var first = ATHLTHQuickRunTimelineAdapter.routeBlock(
            routeID: routeID, title: "Warm-up", distanceMeters: 1000, phase: .warmup)
        first.cardioActivity = .walking
        var second = WorkoutTemplateBlock(sequence: 2, kind: .run, title: "Brisk walk",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 600, targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main)
        second.cardioActivity = .walking
        second.isIndoor = false
        var workout = PlannedSession(id: UUID(), title: "Custom walk", kind: .walking,
            scheduledStart: nil, durationMinutes: nil, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: routeID, exercises: [], notes: nil)
        workout.workoutBlocks = [first, second]
        var configuration = WalkQuickStartConfiguration(
            captureDevice: .iPhone, audioCoach: .disabled, autoPauseEnabled: false,
            spotifyPlaylist: nil, spotifyAutoplay: false, friends: [], socialMode: .physical,
            gearIDs: [])
        configuration.advancedWorkout = workout
        let payload = configuration.trainTogetherInvitePayload
        XCTAssertEqual(payload.workout.id, workout.id)
        XCTAssertEqual(payload.workout.routeID, routeID)
        XCTAssertEqual(payload.workout.resolvedWorkoutBlocks.map(\.resolvedPhase), [.warmup, .main])
        XCTAssertEqual(payload.workout.resolvedWorkoutBlocks.last?.durationSeconds, 600)
    }

    func testStrengthNeverOffersWalkingCompanion() {
        for iPad in [false, true] {
            let tools = ATHLTHQuickStartActivity.strength.availableTools(
                registeredIPad: iPad
            )
            XCTAssertFalse(tools.contains(.companion))
            XCTAssertTrue(tools.contains(.partner))
            XCTAssertTrue(tools.contains(.guidance))
            XCTAssertTrue(tools.contains(.equipment))
            XCTAssertTrue(tools.contains(.spotify))
        }
        XCTAssertTrue(
            ATHLTHQuickStartActivity.running.availableTools(
                registeredIPad: false
            ).contains(.companion)
        )
        XCTAssertTrue(
            ATHLTHQuickStartActivity.walking.availableTools(
                registeredIPad: false
            ).contains(.companion)
        )
    }

    func testIPadControlIsHiddenWithoutConfirmedRegistration() {
        for activity in [
            ATHLTHQuickStartActivity.running, .walking, .strength
        ] {
            XCTAssertFalse(activity.availableTools(
                registeredIPad: false
            ).contains(.iPad))
            XCTAssertTrue(activity.availableTools(
                registeredIPad: true
            ).contains(.iPad))
        }
    }

    func testCoachGuidanceIsNotRunSpecific() {
        XCTAssertEqual(
            ATHLTHQuickStartTool.guidance.title,
            ATHLTHLocalization.choose(
                english: "Coach & guidance",
                norwegian: "Coach og veiledning"
            )
        )
    }

    func testAllWorkoutTypesHaveAnAccessibleTitleAndSymbol() {
        for activity in [
            ATHLTHQuickStartActivity.running, .walking, .strength
        ] {
            for type in activity.types {
                XCTAssertFalse(type.title(for: activity).isEmpty)
                XCTAssertFalse(type.subtitle(for: activity).isEmpty)
                XCTAssertFalse(type.symbol.isEmpty)
            }
        }
    }
}

final class ATHLTHSportsQuickStartTests: XCTestCase {
    func testSportsUsesAnOpenWorkoutAndIsAvailableInCatalogue() {
        let category = ATHLTHTrainAllWorkoutCategoriesSheet.Category.sports
        XCTAssertTrue(category.isAvailable)
        XCTAssertEqual(category.icon, "sportscourt.fill")
        let configuration = CustomQuickWorkoutConfiguration.openTimed(activity: .sports)
        XCTAssertEqual(configuration.activity, .sports)
        XCTAssertEqual(configuration.method, .open)
        XCTAssertEqual(configuration.title, CustomQuickWorkoutActivity.sports.localizedTitle)
        XCTAssertFalse(configuration.audioCoach.enabled)
        XCTAssertFalse(configuration.activity.watchKind.supportsDistanceMetric)
        XCTAssertEqual(ATHLTHOtherSportLiveResolver.resolve(
            kind: configuration.activity.watchKind, distanceMeters: 1_000), .elapsed)
    }

    func testFreeTrainingRemainsOpenAndSeparate() {
        let configuration = CustomQuickWorkoutConfiguration.openTimed()
        XCTAssertEqual(configuration.activity, .other)
        XCTAssertEqual(configuration.method, .open)
        XCTAssertNotEqual(configuration.title, CustomQuickWorkoutConfiguration.openTimed(activity: .sports).title)
    }
}


final class ATHLTHCompletedSportsReviewTests: XCTestCase {
    func testWatchSportsIdentityAndRenameKeepOriginalMetrics() {
        let id = UUID()
        let start = Date()
        var result = WatchWorkoutResult(id: UUID(), kind: .other, healthKitWorkoutUUID: id,
            startedAt: start, endedAt: start.addingTimeInterval(60), duration: 60,
            activeCalories: 50, distanceMeters: 100, averageHeartRate: 150,
            maxHeartRate: 175, routePointCount: 0)
        XCTAssertFalse(SocialPublishableWorkout(watchResult: result).isSports)
        result.isSports = true
        let original = SocialPublishableWorkout(watchResult: result)
        let named = original.renamed("Cageball")
        XCTAssertTrue(named.isSports)
        XCTAssertEqual(named.presentationIcon, "sportscourt.fill")
        XCTAssertEqual(named.title, "Cageball")
        XCTAssertEqual(named.id, id)
        XCTAssertEqual(named.distanceMeters, 100)
        XCTAssertEqual(named.recordedAverageHeartRate, 150)
        XCTAssertEqual(named.recordedMaximumHeartRate, 175)
        XCTAssertNotEqual(original.title, named.title)
    }

    func testNameRejectsWhitespaceAndLimitsLength() {
        XCTAssertNil(ATHLTHCompletedWorkoutNames.clean("   "))
        XCTAssertEqual(ATHLTHCompletedWorkoutNames.clean("  Cageball  "), "Cageball")
        XCTAssertEqual(ATHLTHCompletedWorkoutNames.clean(String(repeating: "a", count: 200))?.count, 100)
    }
}


extension ATHLTHUnifiedQuickStartPresentationTests {
    func testSearchAcceptsEitherLanguageAndRequiresEveryWord() {
        XCTAssertEqual(ATHLTHSettingsShortcut.matches("  COACH  stemme "), [.audio])
        XCTAssertEqual(ATHLTHSettingsShortcut.matches("synkroniser Apple Helse"), [.health])
        XCTAssertEqual(ATHLTHSettingsShortcut.matches("route alerts"), [.navigation])
        XCTAssertEqual(ATHLTHSettingsShortcut.matches("Apple Watch"), [.watch])
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("Spotify klokke").isEmpty)
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("  ").isEmpty)
    }
}

extension ATHLTHUnifiedQuickStartPresentationTests {
    private func workout(_ title: String, date: Date, owner: UUID, session: UUID? = nil,
                         mode: WatchWorkoutStartMode = .onWatch) -> WatchPreparedWorkoutTransfer {
        WatchPreparedWorkoutTransfer(id: UUID(), title: title, summary: "", kind: .walking,
            routeID: nil, runningWorkout: nil, audioCoach: nil, startMode: mode,
            plannedPlanID: session == nil ? nil : UUID(), plannedSessionID: session,
            updatedAt: date, ownerID: owner)
    }

    func testReconnectWithOutOfOrderRetriesAndConsumedCards() {
        let now = Date(), owner = UUID()
        let transfers = (0..<500).map { index in
            workout(String(index), date: now.addingTimeInterval(-Double(index)), owner: owner)
        }
        let expired = workout("Expired", date: now.addingTimeInterval(-86_400), owner: owner)
        let foreign = workout("Other account", date: now, owner: UUID())
        let consumed: Set<UUID> = [transfers[0].id]
        var queue = [transfers[0]]
        for item in Array(transfers.reversed()) + transfers + [expired, foreign] {
            queue = WatchHomeSentQueue.inserting(item, into: queue, consumed: consumed, owner: owner, now: now)
            XCTAssertLessThanOrEqual(queue.count, 24)
        }
        XCTAssertEqual(queue, Array(transfers[1...24]))
    }

    func testTwoManualTransfersAndDuplicateDelivery() {
        let owner = UUID(), now = Date()
        let one = workout("First", date: now.addingTimeInterval(-10), owner: owner)
        let two = workout("Second", date: now, owner: owner)
        let queue = WatchHomeSentQueue.inserting(two, into: [one], consumed: [], owner: owner, now: now)
        XCTAssertEqual(queue.map(\.id), [two.id, one.id])
        XCTAssertEqual(WatchHomeSentQueue.inserting(one, into: queue, consumed: [], owner: owner, now: now), queue)
        XCTAssertEqual(WatchHomeSentQueue.inserting(one, into: [two], consumed: [one.id], owner: owner, now: now), [two])
    }

    func testNewerSameSessionReplacesAndWrongAccountIsRejected() {
        let owner = UUID(), session = UUID(), now = Date()
        let old = workout("Old", date: now.addingTimeInterval(-10), owner: owner, session: session)
        let new = workout("New", date: now, owner: owner, session: session)
        XCTAssertEqual(WatchHomeSentQueue.inserting(new, into: [old], consumed: [], owner: owner, now: now), [new])
        XCTAssertTrue(WatchHomeSentQueue.visible([old], owner: UUID(), now: now).isEmpty)
    }
}


final class ATHLTHWatchDailyFormTransferTests: XCTestCase {
    func testDailyFormScoreAndFreshness() throws {
        let now = Date()
        let form = WatchDailyFormTransfer(score: 76, measuredScore: 80, state: "balanced",
            advice: nil, explanation: nil, sleepSeconds: 25000, hrvMilliseconds: 45,
            restingHeartRate: 53, trainingLoadRatio: 1.1, baselineDays: 10, updatedAt: now)
        XCTAssertEqual(form.validScore, 76)
        XCTAssertTrue(form.isCurrent(now: now))
        var expired = form
        expired.updatedAt = now.addingTimeInterval(-25 * 3600)
        XCTAssertFalse(expired.isCurrent(now: now))
        expired.score = 101
        XCTAssertNil(expired.validScore)
        expired.score = nil
        XCTAssertNil(expired.validScore)
        let decoded = try JSONDecoder().decode(WatchDailyFormTransfer.self, from: JSONEncoder().encode(form))
        XCTAssertEqual(decoded, form)
    }

    func testTreadmillPresetIsOpenAndIsNotAnInterval() {
        let blocks = ATHLTHRunningExercisePreset.treadmill.blocks(in: .main)
        XCTAssertEqual(blocks.count, 1)
        guard let block = blocks.first else { return XCTFail("Missing exercise") }
        XCTAssertNil(block.durationSeconds)
        XCTAssertNil(block.distanceMeters)
        XCTAssertNil(block.groupID)
        XCTAssertNil(block.groupKind)
        XCTAssertNil(block.targetPaceSecondsPerKilometer)
        XCTAssertEqual(block.treadmillInclinePercent, 0)
        let workout = ATHLTHQuickRunTimelineAdapter.exerciseWorkout(from: blocks, environment: .outdoor)
        XCTAssertEqual(ATHLTHQuickRunTimelineAdapter.environment(for: workout), .treadmill)
        XCTAssertNil(ATHLTHQuickRunTimelineAdapter.validationError(for: workout))
    }

    func testTreadmillWalkingIsWalkingAndOpen() {
        let block = ATHLTHRunningExercisePreset.freeCardio(walking: true, treadmill: true)
        XCTAssertEqual(block.cardioActivity, .walking)
        XCTAssertEqual(block.isIndoor, true)
        XCTAssertEqual(block.treadmillInclinePercent, 0)
        XCTAssertNil(block.durationSeconds)
        XCTAssertNil(block.distanceMeters)
        XCTAssertNil(block.groupID)
    }

    func testDisplayPulseToleratesWatchSamplingGapWithoutRelaxingCoachAlerts() {
        let now = Date()
        let sample = now.addingTimeInterval(-25)
        XCTAssertTrue(ATHLTHCoachSensorFreshness.validDisplayHeartRate(145, sampledAt: sample, now: now))
        XCTAssertFalse(ATHLTHCoachSensorFreshness.validHeartRate(145, sampledAt: sample, now: now))
        XCTAssertFalse(ATHLTHCoachSensorFreshness.validDisplayHeartRate(145, sampledAt: now.addingTimeInterval(-46), now: now))
        XCTAssertFalse(ATHLTHCoachSensorFreshness.validDisplayHeartRate(145, sampledAt: nil, now: now))
    }

    func testOpenQuickTreadmillSupportsLiveSummaryTransition() throws {
        let blocks = ATHLTHRunningExercisePreset.treadmill.blocks(in: .main)
        let workout = ATHLTHQuickRunTimelineAdapter.exerciseWorkout(from: blocks, environment: .indoor)
        var routeAlerts = RouteGuardianDraft().configuration
        routeAlerts.enabled = false
        let transfer = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: workout, title: workout.title, routeAlerts: routeAlerts, autoPauseEnabled: false))
        XCTAssertNil(transfer.sourceWorkoutID)
        XCTAssertEqual(transfer.steps.first?.phase, "free")
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canBeginLiveTransition(
            steps: transfer.steps, index: 0, complete: false, awaitingStart: false))
    }
}
