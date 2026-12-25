import XCTest
@testable import ATHLTH

final class AuditRegressionTests: XCTestCase {
    func testPrivacySwitchAndProfileAudienceLimitVisibility() {
        XCTAssertEqual(PrivacyVisibilityRules.scope(enabled: false, current: "public", profile: "public"), "private")
        XCTAssertEqual(PrivacyVisibilityRules.scope(enabled: true, current: "public", profile: "friends"), "friends")
        XCTAssertEqual(PrivacyVisibilityRules.scope(enabled: true, current: "public", profile: "private"), "private")
        XCTAssertEqual(PrivacyVisibilityRules.scope(enabled: true, current: "friends", profile: "public"), "friends")
        var settings = SocialPrivacySettings.fallback(userID: UUID())
        settings.profileVisibility = "public"
        settings.sharePerformanceStats = false
        settings.shareWorkoutTotals = true
        settings.shareGoals = true
        settings.goalsVisibility = "public"
        settings.normalizeSectionVisibility()
        XCTAssertEqual(settings.goalsVisibility, "private")
        XCTAssertFalse(settings.shareGoals)
        XCTAssertNotEqual(settings.performanceStatsVisibility, "private")
        XCTAssertFalse(settings.sharePerformanceStats)
    }

    func testLegacySharedGoalKeepsAllDataButBecomesPrivate() {
        let goal = ATHLTHGoal(title: "Personal goal", category: .strength, notes: "Private note",
                              privacy: .publicVisible, dataSource: .manual)
        var expected = goal
        expected.privacy = .privateOnly
        XCTAssertEqual(goal.privateCopy, expected)
        XCTAssertEqual(goal.privateCopy.privateCopy, expected)
    }

    func testSharedPerformanceDecodesHiddenTotalsAsNilNotZero() throws {
        let owner = UUID()
        let encoded = try JSONSerialization.data(withJSONObject: [
            "user_id": owner.uuidString, "fastest_5k_seconds": 1200
        ])
        let stats = try JSONDecoder().decode(SocialPerformanceStats.self, from: encoded)
        XCTAssertEqual(stats.userID, owner)
        XCTAssertEqual(stats.fastest5KSeconds, 1200)
        XCTAssertNil(stats.totalWorkoutCount)
        XCTAssertNil(stats.totalRunningDistanceMeters)
        XCTAssertNil(stats.longestWorkoutSeconds)
    }

    func testVisitedProfileAudienceNeverWidensPrivateOrFriendsOnlyDetails() {
        for audience in ["private", "friends", "public", "unknown"] {
            XCTAssertTrue(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: audience, isOwner: true, isMutual: false, isBlocked: false))
            XCTAssertFalse(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: audience, isOwner: false, isMutual: true, isBlocked: true))
        }
        XCTAssertFalse(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: "private", isOwner: false, isMutual: true, isBlocked: false))
        XCTAssertFalse(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: "friends", isOwner: false, isMutual: false, isBlocked: false))
        XCTAssertTrue(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: "friends", isOwner: false, isMutual: true, isBlocked: false))
        XCTAssertTrue(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: "public", isOwner: false, isMutual: false, isBlocked: false))
        XCTAssertFalse(ATHLTHVisitedProfilePolicy.canViewDetails(visibility: nil, isOwner: false, isMutual: true, isBlocked: false))
    }

    func testNonPublicProfilesRequireFollowRequest() {
        func card(_ audience: String?) -> SocialProfileCard {
            .init(userID: UUID(), username: nil, displayName: nil, bio: nil, avatarURL: nil,
                  profileVisibility: audience, createdAt: nil, updatedAt: nil)
        }
        XCTAssertFalse(card("public").requiresFollowRequest)
        XCTAssertTrue(card("friends").requiresFollowRequest)
        XCTAssertTrue(card("private").requiresFollowRequest)
        XCTAssertTrue(card(nil).requiresFollowRequest)
    }

    func testProfileGearNeverFeaturesAnOptedOutOrRetiredItem() {
        XCTAssertTrue(ATHLTHProfileGearVisibilityPolicy.shouldFeature(status: .active, showOnProfile: true))
        XCTAssertFalse(ATHLTHProfileGearVisibilityPolicy.shouldFeature(status: .active, showOnProfile: false))
        XCTAssertFalse(ATHLTHProfileGearVisibilityPolicy.shouldFeature(status: .retired, showOnProfile: true))
        let hidden = ProfileGearItem(id: UUID(), userID: UUID(), category: .shoes, name: "Hidden", imageURL: nil,
                                     isFeatured: false, createdAt: nil, updatedAt: nil)
        XCTAssertTrue(ATHLTHProfileGearVisibilityPolicy.visibleItems([hidden], limit: 3).isEmpty)
        var visible = hidden
        visible.isFeatured = true
        XCTAssertEqual(ATHLTHProfileGearVisibilityPolicy.visibleItems([hidden, visible], limit: 3), [visible])
    }

    @MainActor
    func testCompletePreservesDatesWeeksAndExistingSessions() {
        withDefaults { defaults in
            let owner = UUID()
            let existing = session("Keep me")
            var original = plan(owner)
            original.weeks[0].days[0].sessions = [existing]
            let store = AppSessionStore(activePlan: original, defaults: defaults)
            var generated = plan(owner)
            generated.weeks = [generated.weeks[0]]
            generated.weeks[0].days[0].sessions = [session("Must not replace")]
            generated.weeks[0].days[1].sessions = [session("Fill empty day")]
            XCTAssertTrue(store.fillEmptyDaysFromGeneratedProgram(generated, expectedPlanID: original.id, expectedVersion: original.version))
            XCTAssertEqual(store.activePlan?.weeks.count, 2)
            XCTAssertEqual(store.activePlan?.weeks[0].days[0].sessions, [existing])
            XCTAssertEqual(store.activePlan?.weeks[0].days[1].sessions.first?.title, "Fill empty day")
            XCTAssertEqual(store.activePlan?.weeks[1], original.weeks[1])
            XCTAssertEqual(store.activePlan?.startDate, original.startDate)
            XCTAssertEqual(store.activePlan?.endDate, original.endDate)
            let result = store.activePlan
            XCTAssertFalse(store.fillEmptyDaysFromGeneratedProgram(generated, expectedPlanID: original.id, expectedVersion: original.version))
            XCTAssertEqual(store.activePlan, result)
        }
    }

    @MainActor
    func testSignOutAndRelaunchKeepContentSeparatedByAccount() {
        withDefaults { defaults in
            let first = UUID(), second = UUID()
            let saved = plan(first)
            let store = AppSessionStore(defaults: defaults)
            store.applyBackendBootstrap(bootstrap(first))
            store.activePlan = saved
            store.clearAfterSignOut()
            XCTAssertNil(store.activePlan)
            store.applyBackendBootstrap(bootstrap(second))
            XCTAssertNil(store.activePlan)
            XCTAssertTrue(store.savedRoutes.isEmpty)
            store.clearAfterSignOut()
            let relaunched = AppSessionStore(defaults: defaults)
            relaunched.applyBackendBootstrap(bootstrap(first))
            XCTAssertEqual(relaunched.activePlan?.id, saved.id)
            relaunched.clearAfterAccountDeletion()
            relaunched.applyBackendBootstrap(bootstrap(first))
            XCTAssertNil(relaunched.activePlan)
        }
    }

    @MainActor
    func testLegacyPlanIsRestoredOnlyForItsOwner() throws {
        try withDefaults { defaults in
            let owner = UUID()
            let saved = plan(owner)
            defaults.set(try JSONEncoder().encode(saved), forKey: "session.activeTrainingPlan")
            let store = AppSessionStore(defaults: defaults)
            store.applyBackendBootstrap(bootstrap(UUID()))
            XCTAssertNil(store.activePlan)
            store.clearAfterSignOut()
            store.applyBackendBootstrap(bootstrap(owner))
            XCTAssertEqual(store.activePlan?.id, saved.id)
            store.clearAfterAccountDeletion()
            store.applyBackendBootstrap(bootstrap(owner))
            XCTAssertNil(store.activePlan)
        }
    }

    func testCoachStorageCannotBeReadByAnotherAccount() {
        withDefaults { defaults in
            let first = UUID(), second = UUID()
            AccountLocalStorage.write(["experience": "beginner"], name: "coach", userID: first, defaults: defaults)
            XCTAssertNil(AccountLocalStorage.read([String: String].self, name: "coach", userID: second, defaults: defaults))
            XCTAssertEqual(AccountLocalStorage.read([String: String].self, name: "coach", userID: first, defaults: defaults)?["experience"], "beginner")
        }
    }

    @MainActor
    func testAccountDeletionRemovesCoachTranscriptAndCachedInsight() throws {
        try withDefaults { defaults in
            let owner = UUID()
            let cacheKey = "athlth.recoveryAIInsight.\(owner.uuidString).nb"
            defaults.set(Data("Sensitive insight".utf8), forKey: cacheKey)
            let conversation = RecoveryCoachConversationState(
                messages: [
                    RecoveryCoachMessage(
                        role: .user,
                        text: "Private fitness question"
                    )
                ],
                quickQuestions: [],
                contextSignature: nil
            )
            RecoveryCoachConversationPersistence.save(
                conversation,
                userID: owner
            )
            defer {
                RecoveryCoachConversationPersistence.delete(userID: owner)
            }

            let session = AppSessionStore(defaults: defaults)
            session.applyBackendBootstrap(bootstrap(owner))
            XCTAssertNotNil(
                RecoveryCoachConversationPersistence.load(userID: owner)
            )

            session.clearAfterAccountDeletion()
            XCTAssertNil(
                RecoveryCoachConversationPersistence.load(userID: owner)
            )
            XCTAssertNil(defaults.data(forKey: cacheKey))
        }
    }

    @MainActor
    func testAccountDeletionRemovesEverythingStoredUnderTheAccountOnly() {
        withDefaults { defaults in
            let owner = UUID(), other = UUID()
            let names = ["arenaDrafts", "strengthAvailablePlatesV1", "libraryFavorites", "notAddedYet"]
            for name in names {
                AccountLocalStorage.write(["x"], name: name, userID: owner, defaults: defaults)
                AccountLocalStorage.write(["y"], name: name, userID: other, defaults: defaults)
            }
            defaults.set(3, forKey: "athlth.train.today.quickTaps." + owner.uuidString)
            defaults.set("dark", forKey: "settings.appearance")

            let session = AppSessionStore(defaults: defaults)
            session.applyBackendBootstrap(bootstrap(owner))
            session.clearAfterAccountDeletion()
            for name in names {
                XCTAssertNil(defaults.object(forKey: AccountLocalStorage.key(name, userID: owner)), name)
                XCTAssertNotNil(defaults.object(forKey: AccountLocalStorage.key(name, userID: other)), name)
            }
            XCTAssertNil(defaults.object(forKey: "athlth.train.today.quickTaps." + owner.uuidString))
            XCTAssertEqual(defaults.string(forKey: "settings.appearance"), "dark")
            XCTAssertTrue(defaults.bool(forKey: AccountLocalStorage.key("deleted", userID: owner)))

            // A store that was still open saves once more. The next launch removes it.
            AccountLocalStorage.write(["late"], name: "arenaDrafts", userID: owner, defaults: defaults)
            _ = AppSessionStore(defaults: defaults)
            XCTAssertNil(defaults.object(forKey: AccountLocalStorage.key("arenaDrafts", userID: owner)))
            XCTAssertNotNil(defaults.object(forKey: AccountLocalStorage.key("arenaDrafts", userID: other)))
        }
    }

    @MainActor
    func testCoachLocalConversationCanBeDeletedWithoutAffectingOtherAccounts() {
        let first = UUID()
        let second = UUID()
        defer {
            RecoveryCoachConversationPersistence.delete(userID: first)
            RecoveryCoachConversationPersistence.delete(userID: second)
        }

        let saved = RecoveryCoachConversationState(
            messages: [
                RecoveryCoachMessage(
                    role: .user,
                    text: "Example private health question"
                )
            ],
            quickQuestions: ["What's next?"],
            contextSignature: nil
        )

        RecoveryCoachConversationPersistence.save(saved, userID: first)
        XCTAssertEqual(
            RecoveryCoachConversationPersistence.load(userID: first)?
                .messages.first?.text,
            "Example private health question"
        )
        XCTAssertNil(
            RecoveryCoachConversationPersistence.load(userID: second)
        )

        RecoveryCoachConversationPersistence.delete(userID: first)
        XCTAssertNil(
            RecoveryCoachConversationPersistence.load(userID: first)
        )
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "ATHLTHTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private func session(_ title: String) -> PlannedSession {
        PlannedSession(id: UUID(), title: title, kind: .running, exercises: [])
    }

    private func plan(_ owner: UUID) -> TrainingPlan {
        let start = Calendar.current.startOfDay(for: Date())
        return TrainingPlan(id: UUID(), ownerID: owner, title: "Original", summary: "", visibility: .privateOnly, version: 1,
            weeks: (1...2).map { week in
                TrainingPlanWeek(id: UUID(), weekNumber: week, title: "Week \(week)", days: (0..<7).map {
                    TrainingPlanDay(id: UUID(), dayIndex: $0, title: "Day \($0)", sessions: [])
                })
            }, tags: [], createdAt: start, updatedAt: start, startDate: start,
            endDate: Calendar.current.date(byAdding: .day, value: 13, to: start))
    }

    private func bootstrap(_ id: UUID) -> BackendUserBootstrap {
        BackendUserBootstrap(
            profile: BackendProfile(id: id, onboardingCompleted: true, createdAt: Date(), updatedAt: Date()),
            role: BackendAccountRole(userID: id, role: "user"),
            entitlement: BackendSubscriptionEntitlement(userID: id, tier: "free", status: "inactive", source: "none", trialStartedAt: nil, trialEndsAt: nil, appStoreProductID: nil, currentPeriodEndsAt: nil))
    }
}
