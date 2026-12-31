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

    func testFinishedWorkoutShowsRealLengthInsteadOfThePlannedOne() {
        XCTAssertEqual(ATHLTHCalendarFinishedText.title("Styrkeøkt • 15 min"), "Styrkeøkt")
        XCTAssertEqual(ATHLTHCalendarFinishedText.title("Rygg og biceps"), "Rygg og biceps")
        XCTAssertEqual(ATHLTHCalendarFinishedText.title("30 min rolig"), "30 min rolig")
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        XCTAssertEqual(ATHLTHCalendarFinishedText.length(from: start, to: start.addingTimeInterval(26 * 60)), "26 min")
        XCTAssertNil(ATHLTHCalendarFinishedText.length(from: start, to: start.addingTimeInterval(10)))
        let long = ATHLTHCalendarFinishedText.length(from: start, to: start.addingTimeInterval(86 * 60))
        XCTAssertTrue(["1 t 26 min", "1 h 26 min"].contains(long ?? ""))
        let end = start.addingTimeInterval(86 * 60)
        XCTAssertTrue(ATHLTHCalendarFinishedText.detail(start: start, end: end)
            .contains(end.formatted(date: .omitted, time: .shortened)))
    }
}
