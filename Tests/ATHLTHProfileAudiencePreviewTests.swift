import XCTest
@testable import ATHLTH

final class ATHLTHProfileAudiencePreviewTests: XCTestCase {
    private let owner = UUID()

    private func profile() -> SocialFriendProfile {
        var stats = SocialPerformanceStats.previewFixture(userID: owner)
        stats.totalWorkoutCount = 293
        return SocialFriendProfile(
            card: SocialProfileCard(userID: owner, username: "ola", displayName: "Ola", bio: "Bio", avatarURL: nil,
                                    profileVisibility: "public", createdAt: .now, updatedAt: nil),
            canViewDetails: true, trainingFocus: nil, presence: nil, performance: stats, trophies: [], gear: [],
            workoutMedia: [], recentActivities: [], trainingFocuses: ["running"],
            sharedProfile: ATHLTHSharedProfileProjection(
                allowed: ATHLTHProfileSharedSection.allCases.map(\.rawValue), durations: [:], counts: ["running": 4],
                selection: ["record:fastest1K", "record:mostStepsInWorkout"],
                records: ["fastest1K": "4:06", "mostStepsInWorkout": "11 468 steg"]))
    }

    func testFriendsSeeOnlyWhatIsTurnedOn() throws {
        var privacy = SocialPrivacySettings.fallback(userID: owner)
        ATHLTHShowcaseSharing.performance.turnOn(in: &privacy)
        let friend = profile().previewed(as: .friend, privacy: privacy)
        let shared = try XCTUnwrap(friend.sharedProfile)
        XCTAssertEqual(shared.selection, ["record:mostStepsInWorkout"])
        XCTAssertTrue(shared.permits(.gear))
        XCTAssertFalse(shared.permits(.photos))
        XCTAssertNil(friend.performance?.totalWorkoutCount)
    }

    func testTrainingFocusFollowsItsOwnChoice() {
        var privacy = SocialPrivacySettings.fallback(userID: owner)
        XCTAssertTrue(profile().previewed(as: .friend, privacy: privacy).trainingFocuses.isEmpty)
        privacy.trainingFocusVisibility = "friends"
        XCTAssertEqual(profile().previewed(as: .friend, privacy: privacy).trainingFocuses, ["running"])
        XCTAssertTrue(profile().previewed(as: .publicViewer, privacy: privacy).trainingFocuses.isEmpty)
    }

    func testNothingSharedLeavesNoAchievements() throws {
        let friend = profile().previewed(as: .friend, privacy: .fallback(userID: owner))
        XCTAssertEqual(friend.sharedProfile?.selection, ["showcase:empty"])
    }

    @MainActor
    func testANewProfileStartsWithFriendsAndCanBeFound() throws {
        let privacy = SocialPrivacySettings.fallback(userID: owner)
        XCTAssertEqual(privacy.profileVisibility, "friends")
        XCTAssertTrue(privacy.discoverable)
        XCTAssertTrue(privacy.allowFriendRequests)
        let name = "athlth.newProfile.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(settings.profileVisibility, .friends)
        settings.profileVisibility = .publicProfile
        XCTAssertEqual(AppSettingsStore(defaults: defaults).profileVisibility, .publicProfile)
    }

    func testOthersSeeOnlyMostTrainedAndNothingOnAFriendsProfile() {
        var privacy = SocialPrivacySettings.fallback(userID: owner)
        privacy.profileVisibility = "public"
        let visitor = profile().previewed(as: .publicViewer, privacy: privacy)
        XCTAssertEqual(visitor.sharedProfile?.allowed, [ATHLTHProfileSharedSection.mostTrained.rawValue])
        privacy.profileVisibility = "friends"
        XCTAssertFalse(profile().previewed(as: .publicViewer, privacy: privacy).canViewDetails)
        XCTAssertNil(profile().previewed(as: .publicViewer, privacy: privacy).card.bio)
        XCTAssertTrue(profile().previewed(as: .friend, privacy: privacy).canViewDetails)
        privacy.profileVisibility = "private"
        XCTAssertFalse(profile().previewed(as: .friend, privacy: privacy).canViewDetails)
    }

    func testThePublicPageShowsAPublicProfileWhateverIsInUse() {
        var privacy = SocialPrivacySettings.fallback(userID: owner)
        privacy.profileVisibility = "private"
        let visitor = profile().previewed(as: .publicViewer, privacy: privacy.opened(for: .publicViewer))
        XCTAssertTrue(visitor.canViewDetails)
        XCTAssertEqual(visitor.sharedProfile?.allowed, [ATHLTHProfileSharedSection.mostTrained.rawValue])
        XCTAssertEqual(privacy.opened(for: .friend).profileVisibility, "friends")
        privacy.profileVisibility = "public"
        XCTAssertEqual(privacy.opened(for: .friend).profileVisibility, "public")
    }

    func testEveryAccessChoiceHasOnePage() {
        XCTAssertEqual(ATHLTHProfileAccessTab.allCases.map(\.rawValue), ["friends", "public", "private"])
        XCTAssertEqual(Set(ATHLTHProfileAccessTab.allCases.map(\.rawValue)), Set(ATHLTHProfileVisibilityChoice.all))
        XCTAssertNil(ATHLTHProfileAccessTab.privateAccess.audience)
    }

    @MainActor
    func testClubsTheAthleteRunsComeFirst() {
        func row(_ name: String, _ role: String) -> ATHLTHProfileClubRow {
            ATHLTHProfileClubRow(group: CommunityGroupRecord(
                id: UUID(), creatorID: owner, name: name, summary: "", locationName: "", visibility: "public", imageURL: nil,
                headerImageURL: nil, featuredChallengeID: nil, joinMode: "open", membersCanCreateContent: true,
                createdAt: .now, updatedAt: .now), role: role)
        }
        let rows = ATHLTHProfileClubRow.ordered([row("Alfa", "member"), row("Oslo Løpeklubb", "owner"), row("Beta", "admin")])
        XCTAssertEqual(rows.map(\.group.name), ["Oslo Løpeklubb", "Beta", "Alfa"])
        XCTAssertEqual(rows.map(\.initials), ["OL", "B", "A"])
    }
}

private extension SocialPerformanceStats {
    static func previewFixture(userID: UUID) -> SocialPerformanceStats {
        let data = Data(#"{"user_id":"\#(userID.uuidString)"}"#.utf8)
        return try! JSONDecoder().decode(SocialPerformanceStats.self, from: data)
    }
}
