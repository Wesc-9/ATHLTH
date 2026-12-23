import XCTest
@testable import ATHLTH

final class ATHLTHHomeSmartHelpersTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return value
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testStreakCountsWeeksAndIgnoresAnUnfinishedCurrentWeek() {
        let now = day(2026, 12, 23) // Wednesday
        let previousWeeks = [day(2026, 12, 20), day(2026, 12, 10), day(2026, 12, 1)]
        XCTAssertEqual(HomeTrainingStreakPolicy.weeks(activeDays: previousWeeks, now: now, calendar: calendar), 3)
        XCTAssertEqual(HomeTrainingStreakPolicy.weeks(activeDays: previousWeeks + [day(2026, 12, 21)], now: now, calendar: calendar), 4)
        XCTAssertEqual(HomeTrainingStreakPolicy.weeks(activeDays: [day(2026, 12, 10)], now: now, calendar: calendar), 0)
        XCTAssertEqual(HomeTrainingStreakPolicy.weeks(activeDays: [], now: now, calendar: calendar), 0)
    }

    func testWalkQuestionOnlyAppearsAtWalkingPace() {
        XCTAssertTrue(ATHLTHWalkingPaceQuestion.isWalkingPace(duration: 53 * 60, distanceMeters: 4_030))
        XCTAssertFalse(ATHLTHWalkingPaceQuestion.isWalkingPace(duration: 30 * 60, distanceMeters: 5_000))
        XCTAssertFalse(ATHLTHWalkingPaceQuestion.isWalkingPace(duration: 600, distanceMeters: 100))
        XCTAssertFalse(ATHLTHWalkingPaceQuestion.isWalkingPace(duration: nil, distanceMeters: 4_000))
    }

    func testAnswersAreKeptPerAccount() throws {
        let suite = "athlth.tests.activityCorrection"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = UUID(), workout = UUID(), post = UUID()
        ATHLTHActivityCorrectionStore.markWalk([workout], for: account, defaults: defaults)
        ATHLTHActivityCorrectionStore.confirmRun(post, for: account, defaults: defaults)
        XCTAssertEqual(ATHLTHActivityCorrectionStore.walks(for: account, defaults: defaults), [workout])
        XCTAssertTrue(ATHLTHActivityCorrectionStore.isConfirmedRun(post, for: account, defaults: defaults))
        XCTAssertTrue(ATHLTHActivityCorrectionStore.walks(for: UUID(), defaults: defaults).isEmpty)
    }

    func testAutomaticTitlesFollowTheReaderAndTheCorrectedType() {
        let previous = UserDefaults.standard.string(forKey: "settings.language")
        defer { UserDefaults.standard.set(previous, forKey: "settings.language") }
        UserDefaults.standard.set("en", forKey: "settings.language")
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.title("Løpeøkt fullført", metadata: ["kind": "running"]), "Run completed")
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.title("Løpeøkt fullført", metadata: ["kind": "Walking"]), "Walk completed")
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.title("Morgentur med Ola", metadata: nil), "Morgentur med Ola")
        UserDefaults.standard.set("nb", forKey: "settings.language")
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.title("Run completed", metadata: nil), "Løpeøkt fullført")
        XCTAssertEqual(ATHLTHMetricText.kilometers(4.03, digits: 2), "4,03 km")
    }
}
