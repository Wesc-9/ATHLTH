import CoreLocation
import WeatherKit
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutOverviewHelpTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Why a workout can't be saved

    private func exercise(_ title: String, group: UUID? = nil, kind: WorkoutBlockGroupKind? = nil,
                          weight: Double? = nil) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: title)
        block.repetitions = 8
        block.setCount = 3
        block.groupID = group
        block.groupKind = kind
        block.targetWeightKilograms = weight
        return block
    }

    func testAnEmptyWorkoutNeedsAnExercise() {
        XCTAssertEqual(ATHLTHWorkoutSaveIssue.first(in: [], hasTraining: false, lengthMissing: true), .needsExercise)
    }

    func testAGroupSaysHowManyExercisesAreMissing() {
        let group = UUID()
        let one = [exercise("Row", group: group, kind: .superset)]
        XCTAssertEqual(ATHLTHWorkoutSaveIssue.first(in: one, hasTraining: true, lengthMissing: false),
                       .tooFewExercises(group: group, kind: .superset, missing: 1))
        let circuit = [exercise("Row", group: group, kind: .circuit)]
        XCTAssertEqual(ATHLTHWorkoutSaveIssue.first(in: circuit, hasTraining: true, lengthMissing: false),
                       .tooFewExercises(group: group, kind: .circuit, missing: 2))
        let ready = one + [exercise("Press", group: group, kind: .superset)]
        XCTAssertNil(ATHLTHWorkoutSaveIssue.first(in: ready, hasTraining: true, lengthMissing: false))
    }

    func testADropSetPointsAtTheWrongStage() {
        let group = UUID()
        let first = exercise("Curl", group: group, kind: .dropSet, weight: 20)
        let same = exercise("Curl", group: group, kind: .dropSet, weight: 20)
        let empty = exercise("Curl", group: group, kind: .dropSet)
        let lower = exercise("Curl", group: group, kind: .dropSet, weight: 15)
        func issue(_ blocks: [WorkoutTemplateBlock]) -> ATHLTHWorkoutSaveIssue? {
            ATHLTHWorkoutSaveIssue.first(in: blocks, hasTraining: true, lengthMissing: false)
        }
        XCTAssertEqual(issue([first, same]), .dropSetWeightNotLower(block: same.editorDragID))
        XCTAssertEqual(issue([first, empty]), .dropSetWeightMissing(block: empty.editorDragID))
        XCTAssertNil(issue([first, lower]))
    }

    // MARK: Last weight

    private let bench = ExerciseSnapshot(name: "Bench Press", instructions: [], primaryMuscles: ["chest"],
                                         secondaryMuscles: [], equipment: ["barbell"], imageURL: nil)

    private func oneSet(_ reps: Int, _ weight: Double?, warmUp: Bool = false) -> StrengthSetLog {
        var set = StrengthSetLog(id: UUID(), setNumber: 1, plannedReps: reps, plannedWeightKilograms: weight,
                                 completedReps: reps, completedWeightKilograms: weight, rpe: nil,
                                 completedAt: now, restSeconds: 90)
        set.isWarmUp = warmUp
        return set
    }

    private func workout(_ sets: [StrengthSetLog]) -> StrengthWorkoutLog {
        StrengthWorkoutLog(
            id: UUID(), plannedSessionID: nil, watchSessionID: nil, captureDevice: .iPhone,
            trackingMode: .advanced, title: "Strength", startedAt: now, endedAt: now.addingTimeInterval(1_800),
            exercises: [StrengthExerciseLog(id: UUID(), plannedExerciseID: nil, exercise: bench, sets: sets, completedAt: now)],
            healthMetrics: LinkedHealthWorkoutMetrics(
                healthKitWorkoutUUID: nil, duration: nil, activeCalories: nil, averageHeartRate: nil, maxHeartRate: nil))
    }

    func testTheUsualWeightOfTheNewestWorkoutIsShown() {
        let newest = workout([oneSet(10, 40, warmUp: true), oneSet(8, 60), oneSet(8, 60), oneSet(5, 65)])
        let older = workout([oneSet(8, 80)])
        XCTAssertEqual(ATHLTHLastLift.find(bench, in: [newest, older]), ATHLTHLastLift(weightKilograms: 60, repetitions: 8))
    }

    func testEqualCountsShowTheHeaviestAndNoWeightLooksFurtherBack() {
        XCTAssertEqual(ATHLTHLastLift.find(bench, in: [workout([oneSet(12, nil)]), workout([oneSet(8, 60), oneSet(5, 70)])]),
                       ATHLTHLastLift(weightKilograms: 70, repetitions: 5))
        XCTAssertNil(ATHLTHLastLift.find(bench, in: [workout([oneSet(12, nil)])]))
    }

    func testOnlyPlainWeightExercisesGetASuggestion() {
        XCTAssertTrue(ATHLTHLastLift.applies(to: exercise("Bench Press")))
        XCTAssertFalse(ATHLTHLastLift.applies(to: exercise("Bench Press", group: UUID(), kind: .dropSet)))
        var timed = exercise("Plank")
        timed.durationSeconds = 60
        XCTAssertFalse(ATHLTHLastLift.applies(to: timed))
    }

    // MARK: Weather

    func testWeatherNeedsATimeWithinTheForecast() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Oslo"))
        let day = calendar.startOfDay(for: now.addingTimeInterval(2 * 86_400))
        XCTAssertNil(ATHLTHPlannedWorkoutWeather.hour(for: day, now: now, calendar: calendar))
        let evening = day.addingTimeInterval(18 * 3_600)
        XCTAssertEqual(ATHLTHPlannedWorkoutWeather.hour(for: evening.addingTimeInterval(600), now: now, calendar: calendar), evening)
        XCTAssertNil(ATHLTHPlannedWorkoutWeather.hour(for: evening.addingTimeInterval(20 * 86_400), now: now, calendar: calendar))
        XCTAssertNil(ATHLTHPlannedWorkoutWeather.hour(for: evening.addingTimeInterval(-9 * 86_400), now: now, calendar: calendar))
    }

    func testAPositionIsRoundedBeforeItIsSent() {
        let home = CLLocationCoordinate2D(latitude: 59.41237, longitude: 9.06891)
        let sent = ATHLTHAppleWeather.approximate(home)
        XCTAssertEqual(sent.latitude, 59.41, accuracy: 0.000_01)
        XCTAssertEqual(sent.longitude, 9.07, accuracy: 0.000_01)
        // Places in the same square share one request, south and west too.
        XCTAssertEqual(ATHLTHAppleWeather.key(home), "5941,907")
        XCTAssertEqual(ATHLTHAppleWeather.key(CLLocationCoordinate2D(latitude: -33.8568, longitude: -70.6483)), "-3386,-7065")
    }

    @MainActor
    func testEventsOutsideTheForecastAreNotAskedFor() {
        XCTAssertTrue(CommunityEventWeatherStore.hasForecast(for: now.addingTimeInterval(86_400), now: now))
        XCTAssertFalse(CommunityEventWeatherStore.hasForecast(for: now.addingTimeInterval(-10_000), now: now))
        XCTAssertFalse(CommunityEventWeatherStore.hasForecast(for: now.addingTimeInterval(12 * 86_400), now: now))
    }

    func testWeatherIsNamedInTheAppsLanguage() {
        XCTAssertEqual(ATHLTHSkyCondition(.heavyRain), .rain)
        XCTAssertEqual(ATHLTHSkyCondition(.mostlyClear), .clear)
        XCTAssertEqual(ATHLTHSkyCondition(.wintryMix), .sleet)
        XCTAssertFalse(ATHLTHSkyCondition.snow.title.isEmpty)
    }
}
