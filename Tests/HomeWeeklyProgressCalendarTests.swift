import Foundation
import XCTest
@testable import ATHLTH

final class HomeWeeklyProgressCalendarTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        calendar.firstWeekday = 2 // Monday
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: 12
        ))!
    }

    func testWeekDayIndexMatchesCalendarFilteringAndSortAcrossDST() {
        let first = date(2026, 10, 24)
        let second = date(2026, 10, 25)
        let earlier = calendar.date(byAdding: .hour, value: -2, to: second)!
        let rows = [second, first, earlier, second]
        let index = HomeWeeklyDayIndex(rows: rows, calendar: calendar, date: { $0 })
        for day in [first, second, date(2026, 10, 26)] {
            let expected = rows.filter { calendar.isDate($0, inSameDayAs: day) }.sorted()
            XCTAssertEqual(index.rows(on: day), expected)
        }
    }

    func testSportsWeeklyMetricUsesDedicatedIconWithoutRelabelingOtherWorkouts() {
        XCTAssertEqual(HomeWeeklyProgressCalendar.extraWorkoutIcon(activity: .other, sportsOnly: true), "sportscourt.fill")
        XCTAssertEqual(HomeWeeklyProgressCalendar.extraWorkoutIcon(activity: .other, sportsOnly: false), "figure.mixed.cardio")
        XCTAssertEqual(HomeWeeklyProgressCalendar.extraWorkoutIcon(activity: .cycling, sportsOnly: false), WorkoutActivity.cycling.icon)
        XCTAssertEqual(HomeWeeklyProgressCalendar.extraWorkoutIcon(activity: nil, sportsOnly: false), "figure.mixed.cardio")
    }

    func testUpcomingCalendarIncludesTodayAndFourteenFutureDates() throws {
        let reference = date(2026, 10, 23)
        let days = HomeTodayCalendarSchedule.upcomingDays(referenceDate: reference, calendar: calendar)
        let interval = HomeTodayCalendarSchedule.upcomingInterval(referenceDate: reference, calendar: calendar)
        XCTAssertEqual(days.count, 15)
        XCTAssertEqual(days.first, calendar.startOfDay(for: reference))
        XCTAssertEqual(days.last, calendar.date(byAdding: .day, value: 14, to: interval.start))
        XCTAssertEqual(interval.end, calendar.date(byAdding: .day, value: 15, to: interval.start))
        XCTAssertEqual(Set(days).count, 15)
        XCTAssertTrue(days.allSatisfy { calendar.startOfDay(for: $0) == $0 })
    }

    func testWeeklyStrengthAndWalkingMetricUsesDashWhenEmpty() {
        XCTAssertEqual(HomeWeeklyProgressCalendar.workoutCountText(0), "—")
        XCTAssertEqual(HomeWeeklyProgressCalendar.workoutCountText(1), "1")
        XCTAssertEqual(HomeWeeklyProgressCalendar.workoutCountText(12), "12")
    }

    func testWeekPagerMovesExactlyOneCalendarWeekInEitherDirection() {
        let reference = date(2026, 10, 23)
        let current = HomeWeeklyProgressCalendar.weekInterval(
            offset: 0, referenceDate: reference, calendar: calendar
        )
        let next = HomeWeeklyProgressCalendar.weekInterval(
            offset: 1, referenceDate: reference, calendar: calendar
        )
        let previous = HomeWeeklyProgressCalendar.weekInterval(
            offset: -1, referenceDate: reference, calendar: calendar
        )

        // Oslo switches to winter time during this week. Calendar-day
        // navigation must still show Monday-to-Monday without 1-hour drift.
        XCTAssertEqual(calendar.component(.weekday, from: current.start), 2)
        XCTAssertEqual(calendar.component(.weekday, from: next.start), 2)
        XCTAssertEqual(calendar.component(.weekday, from: previous.start), 2)
        XCTAssertEqual(
            calendar.dateComponents([.day], from: current.start, to: next.start).day,
            7
        )
        XCTAssertEqual(
            calendar.dateComponents([.day], from: previous.start, to: current.start).day,
            7
        )
        XCTAssertEqual(current.end, next.start)
        XCTAssertEqual(
            HomeWeeklyProgressCalendar.weekInterval(
                offset: 0, referenceDate: reference, calendar: calendar
            ).start, current.start
        )
    }

    func testPlanStartingWednesdayKeepsWeekAndDayIndexesAligned() {
        let first = date(2026, 4, 8) // Wednesday
        let onMonday = date(2026, 4, 13)
        let nextWednesday = date(2026, 4, 15)
        let previousTuesday = date(2026, 4, 7)

        let initial = HomeWeeklyProgressCalendar.planPosition(
            for: first, startDate: first, calendar: calendar
        )
        XCTAssertEqual(initial?.weekIndex, 0)
        XCTAssertEqual(initial?.dayIndex, 1)

        let monday = HomeWeeklyProgressCalendar.planPosition(
            for: onMonday, startDate: first, calendar: calendar
        )
        XCTAssertEqual(monday?.weekIndex, 0)
        XCTAssertEqual(monday?.dayIndex, 6)

        let later = HomeWeeklyProgressCalendar.planPosition(
            for: nextWednesday, startDate: first, calendar: calendar
        )
        XCTAssertEqual(later?.weekIndex, 1)
        XCTAssertEqual(later?.dayIndex, 1)

        XCTAssertNil(HomeWeeklyProgressCalendar.planPosition(
            for: previousTuesday, startDate: first, calendar: calendar
        ))
    }

    func testCompletedWorkoutTypesUseNorwegianLabels() {
        XCTAssertEqual(
            HomeCompletedWorkoutPresentation.title(for: .running, norwegian: true),
            "Løping"
        )
        XCTAssertEqual(
            HomeCompletedWorkoutPresentation.title(for: .strength, norwegian: true),
            "Styrke"
        )
        XCTAssertEqual(
            HomeCompletedWorkoutPresentation.title(for: .coreTraining, norwegian: true),
            "Kjernetrening"
        )
        XCTAssertEqual(
            HomeCompletedWorkoutPresentation.title(for: .running, norwegian: false),
            "Running"
        )
    }

    func testCompletedWorkoutShowsExplicitFinishTime() {
        let start = date(2026, 11, 11)
        let finish = calendar.date(byAdding: .minute, value: 4, to: start)!
        let clockText = finish.formatted(date: .omitted, time: .shortened)

        XCTAssertEqual(
            HomeCompletedWorkoutPresentation.finishTimeLabel(
                startDate: start, endDate: finish, norwegian: true
            ),
            "Ferdig \(clockText)"
        )
        XCTAssertEqual(
            HomeCompletedWorkoutPresentation.finishTimeLabel(
                startDate: start, endDate: finish, norwegian: false
            ),
            "Finished \(clockText)"
        )
        XCTAssertNil(HomeCompletedWorkoutPresentation.finishTimeLabel(
            startDate: start, endDate: start, norwegian: true
        ))
        XCTAssertNil(HomeCompletedWorkoutPresentation.finishTimeLabel(
            startDate: finish, endDate: start, norwegian: true
        ))
    }

    func testStandaloneShortcutAllowsOnlyTodayAndFutureDays() {
        let now = calendar.date(from: DateComponents(
            year: 2026, month: 10, day: 10, hour: 23, minute: 59
        ))!

        XCTAssertFalse(HomeWeeklyProgressCalendar.canScheduleStandalone(
            on: date(2026, 10, 9), asOf: now, calendar: calendar
        ))
        XCTAssertTrue(HomeWeeklyProgressCalendar.canScheduleStandalone(
            on: date(2026, 10, 10), asOf: now, calendar: calendar
        ))
        XCTAssertTrue(HomeWeeklyProgressCalendar.canScheduleStandalone(
            on: date(2026, 10, 14), asOf: now, calendar: calendar
        ))
    }

    func testWeekPagerWorksForUnscheduledFutureWeeks() {
        let reference = date(2026, 10, 9)
        let interval = HomeWeeklyProgressCalendar.weekInterval(
            offset: 15, referenceDate: reference, calendar: calendar
        )
        XCTAssertEqual(
            calendar.dateComponents(
                [.weekOfYear],
                from: HomeWeeklyProgressCalendar.weekInterval(
                    offset: 0, referenceDate: reference, calendar: calendar
                ).start,
                to: interval.start
            ).weekOfYear,
            15
        )
    }
    func testTappedWorkoutOpensItsOwnPlanOrStandaloneDetail() {
        let scheduled = PlannedSession(
            id: UUID(),
            title: "Styrke bein",
            kind: .strength,
            scheduledStart: date(2026, 10, 14),
            exercises: []
        )
        let standalone = PlannedSession(
            id: UUID(),
            title: "Ekstra løpetur",
            kind: .running,
            scheduledStart: date(2026, 10, 14),
            exercises: []
        )
        let plan = TrainingPlan(
            id: UUID(),
            ownerID: UUID(),
            title: "Aktiv treningsplan",
            summary: "",
            visibility: .privateOnly,
            version: 1,
            weeks: [
                TrainingPlanWeek(
                    id: UUID(),
                    weekNumber: 1,
                    title: "Uke 1",
                    days: [
                        TrainingPlanDay(
                            id: UUID(),
                            dayIndex: 1,
                            title: "Onsdag",
                            sessions: [scheduled]
                        )
                    ]
                )
            ],
            tags: [],
            createdAt: Date(),
            updatedAt: Date()
        )

        XCTAssertEqual(
            HomeWeeklyProgressCalendar.containingPlanID(
                for: scheduled, in: plan
            ), plan.id
        )
        XCTAssertNil(
            HomeWeeklyProgressCalendar.containingPlanID(
                for: standalone, in: plan
            )
        )
        XCTAssertNil(
            HomeWeeklyProgressCalendar.containingPlanID(
                for: scheduled, in: nil
            )
        )
    }


    func testTodayCalendarKeepsDistinctWorkoutsAtSameTimeWithoutTruncation() {
        let day = date(2026, 12, 5)
        let start = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day)!
        let workouts = (0..<6).map { index in
            PlannedSession(id: UUID(), title: "Workout \(index)",
                kind: index.isMultiple(of: 2) ? .strength : .walking,
                scheduledStart: start, exercises: [])
        }
        let visible = HomeTodayCalendarSchedule.workouts(
            plan: nil, standalone: workouts, on: day, calendar: calendar)
        XCTAssertEqual(visible.count, 6)
        XCTAssertEqual(Set(visible.map(\.id)), Set(workouts.map(\.id)))
        XCTAssertEqual(visible.map(\.id), workouts.map(\.id).sorted { $0.uuidString < $1.uuidString })
    }

    func testTodayCalendarIncludesStandaloneWithoutAnActivePlan() {
        let today = date(2026, 10, 19)
        let scheduled = PlannedSession(
            id: UUID(), title: "4 × 4 intervaller", kind: .running,
            scheduledStart: today, exercises: []
        )
        let tomorrow = PlannedSession(
            id: UUID(), title: "Restitusjonsløp", kind: .running,
            scheduledStart: date(2026, 10, 20), exercises: []
        )

        let visible = HomeTodayCalendarSchedule.workouts(
            plan: nil, standalone: [tomorrow, scheduled],
            on: today, calendar: calendar
        )

        XCTAssertEqual(visible.map(\.id), [scheduled.id])
    }

    func testTodayCalendarMergesPlanAndStandaloneChronologically() {
        let day = date(2026, 10, 19)
        let early = day.addingTimeInterval(-60 * 60)
        let late = day.addingTimeInterval(60 * 60)
        let planned = PlannedSession(
            id: UUID(), title: "Styrke", kind: .strength,
            scheduledStart: late, exercises: []
        )
        let extra = PlannedSession(
            id: UUID(), title: "Intervaller", kind: .running,
            scheduledStart: early, exercises: []
        )
        let plan = TrainingPlan(
            id: UUID(), ownerID: UUID(), title: "Plan", summary: "",
            visibility: .privateOnly, version: 1,
            weeks: [TrainingPlanWeek(
                id: UUID(), weekNumber: 1, title: "Uke 1",
                days: [TrainingPlanDay(
                    id: UUID(), dayIndex: 1, title: "Mandag",
                    sessions: [planned]
                )]
            )],
            tags: [], createdAt: day, updatedAt: day,
            startDate: calendar.startOfDay(for: day)
        )

        let visible = HomeTodayCalendarSchedule.workouts(
            plan: plan, standalone: [extra],
            on: day, calendar: calendar
        )

        XCTAssertEqual(visible.map(\.id), [extra.id, planned.id])
        XCTAssertNil(
            HomeWeeklyProgressCalendar.containingPlanID(
                for: extra, in: plan
            )
        )
        XCTAssertEqual(
            HomeWeeklyProgressCalendar.containingPlanID(
                for: planned, in: plan
            ), plan.id
        )
    }

    func testTodayCalendarDoesNotDuplicateAWorkoutSavedInBothSources() {
        let day = date(2026, 10, 19)
        let original = PlannedSession(
            id: UUID(), title: "Intervaller", kind: .running,
            scheduledStart: day, exercises: []
        )
        var revised = original
        revised.title = "Intervaller (oppdatert)"
        let plan = TrainingPlan(
            id: UUID(), ownerID: UUID(), title: "Plan", summary: "",
            visibility: .privateOnly, version: 1,
            weeks: [TrainingPlanWeek(
                id: UUID(), weekNumber: 1, title: "Uke 1",
                days: [TrainingPlanDay(
                    id: UUID(), dayIndex: 1, title: "Mandag",
                    sessions: [original]
                )]
            )],
            tags: [], createdAt: day, updatedAt: day,
            startDate: calendar.startOfDay(for: day)
        )

        let visible = HomeTodayCalendarSchedule.workouts(
            plan: plan, standalone: [revised],
            on: day, calendar: calendar
        )

        XCTAssertEqual(visible.count, 1)
        XCTAssertEqual(visible.first?.title, "Intervaller (oppdatert)")
    }

}


final class HomeTodayRecordedWorkoutPolicyTests: XCTestCase {
    func testCompletedUnplannedWorkoutAppearsToday() {
        let now = Date()
        let start = now.addingTimeInterval(-1_800)
        let end = now.addingTimeInterval(-500)
        XCTAssertTrue(HomeTodayRecordedWorkoutPolicy.shouldShow(
            startedAt: start,
            endedAt: end,
            plannedRecordedStarts: [],
            today: end
        ))
    }

    func testActualCompletedPlannedWorkoutNotDuplicated() {
        let date = Date()
        let start = date.addingTimeInterval(-3_000)
        let end = date.addingTimeInterval(-2_400)
        XCTAssertFalse(HomeTodayRecordedWorkoutPolicy.shouldShow(
            startedAt: start,
            endedAt: end,
            plannedRecordedStarts: [start.addingTimeInterval(30)],
            today: end
        ))
    }

    func testPastWorkoutAndUnfinishedRecordingNotPresentedAsToday() {
        let today = Date()
        let yesterday = today.addingTimeInterval(-86_400)
        XCTAssertFalse(HomeTodayRecordedWorkoutPolicy.shouldShow(
            startedAt: yesterday.addingTimeInterval(-900),
            endedAt: yesterday,
            plannedRecordedStarts: [],
            today: today
        ))
        XCTAssertFalse(HomeTodayRecordedWorkoutPolicy.shouldShow(
            startedAt: today,
            endedAt: today.addingTimeInterval(-30),
            plannedRecordedStarts: [],
            today: today
        ))
    }

    func testDeliberateWeeklySwipeMovesExactlyOneWeek() {
        XCTAssertEqual(HomeWeeklyProgressSwipePolicy.weekDelta(horizontal: 65, vertical: 10), -1)
        XCTAssertEqual(HomeWeeklyProgressSwipePolicy.weekDelta(horizontal: -180, vertical: 20), 1)
        XCTAssertEqual(HomeWeeklyProgressSwipePolicy.weekDelta(horizontal: 64, vertical: 0), 0)
        XCTAssertEqual(HomeWeeklyProgressSwipePolicy.weekDelta(horizontal: 100, vertical: 60), 0)
        XCTAssertEqual(HomeWeeklyProgressSwipePolicy.weekDelta(horizontal: 10, vertical: 120), 0)
    }
}
