import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHWorkoutDefaultVisibilityTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "athlth.workoutVisibilityTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testNewWorkoutVisibilityDefaultsToFriendsWithoutPublishingBeforeSave() {
        let defaults = freshDefaults()
        let settings = AppSettingsStore(defaults: defaults)

        XCTAssertEqual(settings.defaultActivityVisibility, .friends)
        XCTAssertFalse(settings.autoPublishCompletedWorkouts)
        XCTAssertEqual(
            defaults.string(forKey: "settings.defaultActivityVisibility"),
            ProfileVisibility.friends.rawValue
        )
    }

    func testStoredAudienceIsPreservedWithoutWidening() {
        let defaults = freshDefaults()
        defaults.set(ProfileVisibility.friends.rawValue, forKey: "settings.defaultActivityVisibility")
        let settings = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(settings.defaultActivityVisibility, .friends)
        settings.defaultActivityVisibility = .publicProfile
        XCTAssertEqual(AppSettingsStore(defaults: defaults).defaultActivityVisibility, .publicProfile)
    }

    func testNewCompletionReviewDefaultsToFriendsExceptExplicitPrivacyChoices() {
        func audience(_ configured: ProfileVisibility = .friends,
                      _ profile: ProfileVisibility = .publicProfile,
                      _ choice: Bool? = nil,
                      _ new: Bool = true) -> ProfileVisibility {
            FriendFeedSharingPreference.reviewVisibility(
                configured: configured, profile: profile,
                explicitChoice: choice, isNewCompletion: new)
        }
        XCTAssertEqual(audience(), .friends)
        XCTAssertEqual(audience(.publicProfile), .friends)
        XCTAssertEqual(audience(.privateOnly), .privateOnly)
        XCTAssertEqual(audience(.friends, .privateOnly), .privateOnly)
        XCTAssertEqual(audience(.friends, .publicProfile, false), .privateOnly)
        XCTAssertEqual(audience(.friends, .publicProfile, true), .friends)
        XCTAssertEqual(audience(.friends, .publicProfile, nil, false), .privateOnly)
    }

    func testExplicitPrivateChoiceIsNotMadePublic() {
        let defaults = freshDefaults()
        defaults.set(
            ProfileVisibility.privateOnly.rawValue,
            forKey: "settings.defaultActivityVisibility"
        )
        let settings = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(settings.defaultActivityVisibility, .privateOnly)
        XCTAssertFalse(settings.autoPublishCompletedWorkouts)
    }

    func testMigrationDoesNotChangeExistingProfilePrivacy() {
        let defaults = freshDefaults()
        defaults.set(
            ProfileVisibility.privateOnly.rawValue,
            forKey: "settings.profileVisibility"
        )
        let settings = AppSettingsStore(defaults: defaults)
        XCTAssertEqual(settings.profileVisibility, .privateOnly)
        XCTAssertEqual(settings.defaultActivityVisibility, .friends)
        XCTAssertFalse(settings.autoPublishCompletedWorkouts)
    }
}
