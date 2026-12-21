import XCTest
@testable import ATHLTH

final class ATHLTHHealthReinstallAuthorizationTests: XCTestCase {
    func testRecoverPreviouslyReviewedFullPermissionSetWithoutLocalDefaults() {
        XCTAssertTrue(HealthKitManager.mayRestoreAuthorizationMarker(
            existingMarker: false, requestUnnecessary: true, priorWorkoutWriteDecision: false))
    }
    func testRecoverPartiallyReviewedPermissionSetWithoutLocalDefaults() {
        XCTAssertTrue(HealthKitManager.mayRestoreAuthorizationMarker(
            existingMarker: false, requestUnnecessary: false, priorWorkoutWriteDecision: true))
    }
    func testFreshInstallStillRequiresExplicitSystemPermissionReview() {
        XCTAssertFalse(HealthKitManager.mayRestoreAuthorizationMarker(
            existingMarker: false, requestUnnecessary: false, priorWorkoutWriteDecision: false))
    }
    func testOptionalNewTypesDoNotInvalidateExistingSetup() {
        XCTAssertTrue(HealthKitManager.mayRestoreAuthorizationMarker(
            existingMarker: true, requestUnnecessary: false, priorWorkoutWriteDecision: false))
    }
}
