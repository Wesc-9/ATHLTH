import XCTest
@testable import ATHLTH

final class OnboardingIntroTests: XCTestCase {
    /// The opening is swapped for the ordinary sign-in screen at its end, so
    /// everything must have come to rest by then.
    func testEverythingIsAtRestWhenTheOpeningEnds() {
        let end = OnboardingIntro.end
        XCTAssertEqual(OnboardingIntro.travel(end), 1, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.logoScale(end), 1, accuracy: 0.001)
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

    func testTheOpeningStartsWithOnlyASmallLogoOnBlack() {
        let start = OnboardingIntro.start
        XCTAssertEqual(OnboardingIntro.travel(start), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.logoScale(start), 0.74, accuracy: 0.005)
        XCTAssertEqual(OnboardingIntro.light(start), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.roomOpacity(start), 0, accuracy: 0.001)
        XCTAssertEqual(OnboardingIntro.letter(start, stepsFromMiddle: 0.5), 0, accuracy: 0.001)
        XCTAssertGreaterThan(OnboardingIntro.buttons.lowerBound, start)
    }
}
