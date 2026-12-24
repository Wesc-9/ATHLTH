import XCTest
@testable import ATHLTH

final class OnboardingIntroTests: XCTestCase {
    /// The opening is swapped for the ordinary sign-in screen at its end, so
    /// everything must have come to rest by then.
    func testEverythingIsAtRestWhenTheOpeningEnds() {
        let end = OnboardingIntro.end
        XCTAssertEqual(OnboardingIntro.travel(end), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.logoScale(end, from: 0.65), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.daylight(end), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.heartbeat(end), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.light(end), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.letter(end, stepsFromMiddle: 2.5), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.roomOpacity(end), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.roomDarkness(end), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.roomScale(end), 1, accuracy: 0.001)
        for part in [OnboardingIntro.tagline, OnboardingIntro.buttons, OnboardingIntro.legal] {
            XCTAssertLessThanOrEqual(part.upperBound, end)
        }
    }

    func testTheOpeningStartsAsTheWhiteStartImage() {
        let start = OnboardingIntro.start
        XCTAssertEqual(OnboardingIntro.travel(start), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.daylight(start), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.logoScale(start, from: 0.65), 0.65, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.light(start), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.roomOpacity(start), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.letter(start, stepsFromMiddle: 0.5), 0, accuracy: 0.001)
        XCTAssertGreaterThan(OnboardingIntro.buttons.lowerBound, start)
    }

    /// The screen is completely dark before the light runs through the logo, and
    /// the shadow over the photo is in place before the photo appears.
    func testThePartsFollowEachOther() {
        XCTAssertEqual(OnboardingIntro.daylight(0.28), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.light(0.28), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.roomOpacity(OnboardingIntro.shade.upperBound), 0, accuracy: 0.001)
    }

    @MainActor
    func testTheAppOpensOnHomeOncePerStartAndAfterANewSignIn() {
        ATHLTHRootOpening.startOver()
        XCTAssertTrue(ATHLTHRootOpening.isFirst())
        XCTAssertFalse(ATHLTHRootOpening.isFirst())
        ATHLTHRootOpening.startOver()
        XCTAssertTrue(ATHLTHRootOpening.isFirst())
        ATHLTHRootOpening.startOver()
    }
}
