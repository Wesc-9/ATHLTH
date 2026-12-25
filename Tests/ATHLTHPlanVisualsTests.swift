import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHPlanVisualsTests: XCTestCase {
    private func step(_ kind: WorkoutTemplateBlockKind, _ title: String, seconds: Double? = nil, meters: Double? = nil,
                      repetitions: Int? = nil, phase: WorkoutPhaseKind) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: 1, kind: kind, title: title, exerciseSlug: nil, distanceMeters: meters,
            repetitions: repetitions, durationSeconds: seconds, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase)
    }

    func testFourTimesFourShowsFourHardEfforts() throws {
        var blocks = [step(.run, "Oppvarming", seconds: 600, phase: .warmup)]
        for index in 0..<4 {
            blocks.append(step(.run, "Drag", seconds: 240, phase: .main))
            if index < 3 { blocks.append(step(.rest, "Pause", seconds: 180, phase: .main)) }
        }
        blocks.append(step(.run, "Nedjogg", seconds: 300, phase: .cooldown))
        let shape = try XCTUnwrap(ATHLTHPlanWorkoutShape.segments(for: blocks, kind: .running))
        let hardEfforts = shape.filter { $0.effort > 0.8 }
        XCTAssertEqual(hardEfforts.count, 4)
        // 10 min warm-up, 4 x 4 min, 3 x 3 min and 5 min cool-down.
        var total: Double = 0
        for segment in shape { total += segment.seconds }
        XCTAssertEqual(total, 2_400)
        XCTAssertEqual(shape.first?.seconds, 600)
        XCTAssertLessThan(try XCTUnwrap(shape.first).effort, 0.5)
    }

    func testAnEasyRunIsOneCalmLine() throws {
        var run = step(.run, "Rolig", seconds: 2_400, phase: .main)
        run.targetHeartRateZone = 2
        let shape = try XCTUnwrap(ATHLTHPlanWorkoutShape.segments(for: [run], kind: .running))
        XCTAssertEqual(shape.count, 1)
        XCTAssertLessThan(shape[0].effort, 0.5)
    }

    func testNothingIsDrawnWithoutKnownLengths() {
        let open = step(.run, "Fri løping", phase: .main)
        XCTAssertNil(ATHLTHPlanWorkoutShape.segments(for: [open], kind: .running))
        let squat = step(.exercise, "Knebøy", repetitions: 8, phase: .main)
        XCTAssertNil(ATHLTHPlanWorkoutShape.segments(for: [squat], kind: .strength), "Strength shows its exercises instead")
        XCTAssertNil(ATHLTHPlanWorkoutShape.segments(for: [], kind: .running))
    }

    func testBarsFollowTheTimeAndStayVisible() {
        XCTAssertEqual(ATHLTHPlanBars.barHeight(minutes: 60, scale: 60, height: 46), 46)
        XCTAssertEqual(ATHLTHPlanBars.barHeight(minutes: 30, scale: 60, height: 46), 23)
        XCTAssertEqual(ATHLTHPlanBars.barHeight(minutes: 1, scale: 200, height: 46), 5)
        XCTAssertEqual(ATHLTHPlanBars.barHeight(minutes: 0, scale: 60, height: 46), 0)
    }

    func testLongPlansKeepAFewLabels() {
        let labels = (0..<52).filter { ATHLTHPlanWeeksTrend.showsLabel(week: $0, of: 52) }
        XCTAssertEqual(labels.first, 0)
        XCTAssertEqual(labels.last, 51)
        XCTAssertLessThanOrEqual(labels.count, 8)
        XCTAssertTrue((0..<12).allSatisfy { ATHLTHPlanWeeksTrend.showsLabel(week: $0, of: 12) })
        XCTAssertFalse(ATHLTHPlanWeeksTrend.isUseful([0, 0]))
        XCTAssertFalse(ATHLTHPlanWeeksTrend.isUseful([90]))
        XCTAssertTrue(ATHLTHPlanWeeksTrend.isUseful([90, 0]))
    }

    func testTheFirstWorkoutIsTheNextOneInThePlan() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9)))
        func session(_ title: String) -> PlannedSession {
            PlannedSession(id: UUID(), title: title, kind: .running, scheduledStart: nil, durationMinutes: 40,
                           targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil, routeID: nil,
                           exercises: [], notes: nil)
        }
        let week = TrainingPlanWeek(id: UUID(), weekNumber: 1, title: "", days: [
            TrainingPlanDay(id: UUID(), dayIndex: 1, title: "", sessions: [session("Torsdag")]),
            TrainingPlanDay(id: UUID(), dayIndex: 2, title: "", sessions: []),
            TrainingPlanDay(id: UUID(), dayIndex: 4, title: "", sessions: [session("Søndag")])
        ])
        XCTAssertEqual(ATHLTHPlanReadyCard.firstWorkout(in: [week], start: start, now: start, calendar: calendar)?.title, "Torsdag")
        let friday = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        let next = try XCTUnwrap(ATHLTHPlanReadyCard.firstWorkout(in: [week], start: start, now: friday, calendar: calendar))
        XCTAssertEqual(next.title, "Søndag")
        XCTAssertEqual(calendar.component(.day, from: next.date), 27)
        XCTAssertEqual(ATHLTHPlanReadyCard.minutes(in: week), 80)
        let later = try XCTUnwrap(calendar.date(byAdding: .day, value: 30, to: start))
        XCTAssertNil(ATHLTHPlanReadyCard.firstWorkout(in: [week], start: start, now: later, calendar: calendar))
    }

    func testACombinedDayIsNotNagging() {
        func finding(_ kind: ATHLTHPlanWeekBalanceAdvisor.Finding.Kind) -> ATHLTHPlanWeekBalanceAdvisor.Finding {
            .init(kind: kind, dayIndex: 1, title: "", detail: "")
        }
        XCTAssertNil(ATHLTHPlanWeekBalanceAdvisor.mostUseful(in: [finding(.mixedDay)]))
        XCTAssertEqual(ATHLTHPlanWeekBalanceAdvisor.mostUseful(
            in: [finding(.mixedDay), finding(.crowdedWeek), finding(.longDay)])?.kind, .longDay)
    }
}
