import XCTest
@testable import ATHLTH

final class ATHLTHHealthLaunchPolicyTests: XCTestCase {
    private typealias Policy = ATHLTHHealthLaunchPolicy

    func testOneInterruptedReadDoesNotEmptyHomeForTheWholeLaunch() {
        let count = Policy.interruptions(previous: 0, wasInterrupted: true)
        XCTAssertEqual(count, 1)
        XCTAssertFalse(Policy.pausesWholeLaunch(interruptions: count, wasInterrupted: true))
    }

    func testRepeatedInterruptionsStillStopACrashLoop() {
        let count = Policy.interruptions(previous: 1, wasInterrupted: true)
        XCTAssertTrue(Policy.pausesWholeLaunch(interruptions: count, wasInterrupted: true))
        // The next clean launch reads again, but keeps the count until a read succeeds.
        let next = Policy.interruptions(previous: count, wasInterrupted: false)
        XCTAssertEqual(next, 2)
        XCTAssertFalse(Policy.pausesWholeLaunch(interruptions: next, wasInterrupted: false))
        XCTAssertTrue(Policy.pausesWholeLaunch(
            interruptions: Policy.interruptions(previous: next, wasInterrupted: true), wasInterrupted: true))
    }

    func testACleanLaunchIsNeverPaused() {
        XCTAssertFalse(Policy.pausesWholeLaunch(
            interruptions: Policy.interruptions(previous: 0, wasInterrupted: false), wasInterrupted: false))
    }
}
