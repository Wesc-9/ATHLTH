import Foundation
import XCTest
@testable import ATHLTH

final class ExploreOpeningHoursTests: ATHLTHNorwegianTextTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }

    private func localDate(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
    }

    func testDailyBuranHoursAndMidnightBoundary() throws {
        let schedule = try XCTUnwrap(ExploreWeeklyOpeningHours.parse("Mo-Su,PH 05:00-24:00"))
        XCTAssertEqual(schedule.days.count, 7)
        XCTAssertEqual(schedule.days[0]?.first?.title, "05:00–00:00")
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 6, 4, 59), calendar: calendar), false)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 6, 5), calendar: calendar), true)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 6, 23, 59), calendar: calendar), true)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 7, 0), calendar: calendar), false)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 25, 12), calendar: calendar), true)
    }

    func testSplitHoursAndExplicitClosures() throws {
        let schedule = try XCTUnwrap(ExploreWeeklyOpeningHours.parse("Mo-Fr 06:00-12:00,14:00-22:00; Sa 08:00-18:00; Su off; PH off"))
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 7, 13), calendar: calendar), false)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 7, 15), calendar: calendar), true)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 6, 15), calendar: calendar), false)
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 25, 15), calendar: calendar), false)
    }

    func testMissingHolidayOrWeekdayIsUnknown() throws {
        let schedule = try XCTUnwrap(ExploreWeeklyOpeningHours.parse("Mo-Fr 05:00-23:00"))
        XCTAssertNil(schedule.isOpen(at: try localDate(12, 6, 12), calendar: calendar))
        XCTAssertNil(schedule.isOpen(at: try localDate(12, 25, 12), calendar: calendar))
        XCTAssertNil(schedule.isOpen(at: try localDate(4, 3, 12), calendar: calendar))
    }

    func testUnsupportedSchedulesFailClosedWithoutGuessing() {
        for value in ["Mo-Fr 22:00-03:00", "Apr-Oct Mo-Su 10:00-18:00", "Mo-Fr sunrise-sunset", "Mo-Su 05:00-24:00; Fr 06:00-22:00", "Mo-Su 25:00-26:00"] {
            XCTAssertNil(ExploreWeeklyOpeningHours.parse(value), value)
        }
    }

    func testAlwaysOpen() throws {
        let schedule = try XCTUnwrap(ExploreWeeklyOpeningHours.parse("24/7"))
        XCTAssertEqual(schedule.isOpen(at: try localDate(12, 25, 0), calendar: calendar), true)
        XCTAssertEqual(schedule.days[0]?.first?.title, "Døgnåpent")
    }
}
