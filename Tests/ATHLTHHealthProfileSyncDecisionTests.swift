import XCTest
@testable import ATHLTH

final class ATHLTHHealthProfileSyncDecisionTests: XCTestCase {
    func testFirstDeviceNeverOverwritesExistingDifferentProfile() {
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: nil, localIsEmpty: false), .conflict)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: nil, localIsEmpty: true), .download)
    }

    func testOneSidedChangesAndConcurrentEdits() {
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: "a", localIsEmpty: false), .download)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: "b", localIsEmpty: false), .upload)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "b", acknowledged: "c", localIsEmpty: false), .conflict)
        XCTAssertEqual(ATHLTHHealthProfileSyncDecision.choose(local: "a", remote: "a", acknowledged: nil, localIsEmpty: false), .unchanged)
    }

    func testHybridUploadContainsOnlyExplicitAccountValues() {
        var profile = HealthProfileBasics.empty
        profile.weightKilograms = 75
        profile.heightCentimeters = 180
        profile.maximumHeartRateBPM = 190
        let projected = ATHLTHHybridHealthProfilePolicy.accountValues(profile,
            sources: ["weight": .appleHealth, "height": .localUnknown, "maximumHeartRate": .manual])
        XCTAssertNil(projected.weightKilograms)
        XCTAssertNil(projected.heightCentimeters)
        XCTAssertEqual(projected.maximumHeartRateBPM, 190)
    }

    func testAppleHealthUpdatesOnlyItsOwnFieldsAndNeverManualHRmax() {
        var current = HealthProfileBasics.empty
        current.weightKilograms = 75
        current.heightCentimeters = 180
        current.maximumHeartRateBPM = 193
        var apple = HealthProfileBasics.empty
        apple.weightKilograms = 74
        apple.heightCentimeters = 181
        apple.maximumHeartRateBPM = 200
        let (effective, sources) = ATHLTHHybridHealthProfilePolicy.mergeApple(apple, into: current,
            sources: ["weight": .appleHealth, "height": .manual, "maximumHeartRate": .account])
        XCTAssertEqual(effective.weightKilograms, 74)
        XCTAssertEqual(effective.heightCentimeters, 180)
        XCTAssertEqual(effective.maximumHeartRateBPM, 193)
        XCTAssertEqual(sources["weight"], .appleHealth)
        XCTAssertEqual(sources["height"], .manual)
        let (missing, _) = ATHLTHHybridHealthProfilePolicy.mergeApple(.empty, into: effective, sources: sources)
        XCTAssertEqual(missing, effective)
    }

    func testAccountDownloadAndDeletionPreserveIndependentHealthValues() {
        var current = HealthProfileBasics.empty
        current.weightKilograms = 75
        var remote = HealthProfileBasics.empty
        remote.maximumHeartRateBPM = 195
        let (merged, sources) = ATHLTHHybridHealthProfilePolicy.mergeAccount(remote, into: current,
            sources: ["weight": .appleHealth])
        XCTAssertEqual(merged.weightKilograms, 75)
        XCTAssertEqual(merged.maximumHeartRateBPM, 195)
        XCTAssertEqual(sources["maximumHeartRate"], .account)
        let (removed, after) = ATHLTHHybridHealthProfilePolicy.mergeAccount(.empty, into: merged, sources: sources)
        XCTAssertNil(removed.maximumHeartRateBPM)
        XCTAssertNil(after["maximumHeartRate"])
        XCTAssertEqual(removed.weightKilograms, 75)
        XCTAssertEqual(after["weight"], .appleHealth)
    }

    func testLegacyMixedProfileNeverAssumesUnknownDataIsManual() {
        var current = HealthProfileBasics.empty
        current.weightKilograms = 75
        current.maximumHeartRateBPM = 190
        let sources = ATHLTHHybridHealthProfilePolicy.legacySources(current, source: .mixed)
        XCTAssertEqual(sources["weight"], .localUnknown)
        XCTAssertEqual(sources["maximumHeartRate"], .manual)
        let account = ATHLTHHybridHealthProfilePolicy.accountValues(current, sources: sources)
        XCTAssertNil(account.weightKilograms)
        XCTAssertEqual(account.maximumHeartRateBPM, 190)
        var remote = HealthProfileBasics.empty
        remote.weightKilograms = 77
        XCTAssertTrue(ATHLTHHybridHealthProfilePolicy.hasUnknownConflict(remote, current: current, sources: sources))
    }
}
