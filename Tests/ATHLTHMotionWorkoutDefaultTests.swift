import XCTest
@testable import ATHLTH

final class ATHLTHMotionWorkoutDefaultTests: XCTestCase {
    private var suite = ""

    override func setUp() {
        suite = "MotionDefault.\(UUID().uuidString)"
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private var defaults: UserDefaults {
        UserDefaults(suiteName: suite)!
    }

    func testANewWorkoutIsOffUntilThisAthleteTurnsItOn() {
        let me = UUID(), other = UUID()
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.accountDefault(owner: me, defaults: defaults))
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.asks(owner: me, defaults: defaults))
        ATHLTHMotionWorkoutDefault.activate(owner: me, includeMotion: nil, defaults: defaults)
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.asks(owner: me, defaults: defaults))

        ATHLTHMotionWorkoutDefault.setAccountDefault(true, owner: me, defaults: defaults)
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.accountDefault(owner: other, defaults: defaults))
        ATHLTHMotionWorkoutDefault.activate(owner: me, includeMotion: nil, defaults: defaults)
        XCTAssertTrue(ATHLTHMotionWorkoutDefault.asks(owner: me, defaults: defaults))
        // This workout can still leave it off without changing the account.
        ATHLTHMotionWorkoutDefault.activate(owner: me, includeMotion: false, defaults: defaults)
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.asks(owner: me, defaults: defaults))
        XCTAssertTrue(ATHLTHMotionWorkoutDefault.accountDefault(owner: me, defaults: defaults))
    }

    func testTheFirstPublishDoesNotOverwriteAWorkoutThatAlreadyChose() {
        let owner = UUID()
        XCTAssertTrue(ATHLTHMotionWorkoutDefault.publishDefaultIfUnset(owner: owner, defaults: defaults))
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.asks(owner: owner, defaults: defaults))
        ATHLTHMotionWorkoutDefault.activate(owner: owner, includeMotion: true, defaults: defaults)
        XCTAssertFalse(ATHLTHMotionWorkoutDefault.publishDefaultIfUnset(owner: owner, defaults: defaults))
        XCTAssertTrue(ATHLTHMotionWorkoutDefault.asks(owner: owner, defaults: defaults))
    }
}
