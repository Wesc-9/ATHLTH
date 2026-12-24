#if targetEnvironment(simulator)
import CoreLocation
import SwiftUI
import UIKit

/// Example content for the App Store pictures. It exists only in the simulator
/// and only with both launch arguments, so nothing here can reach a phone, a
/// TestFlight build or a real account. The workouts and the friends are invented.
@MainActor
enum ATHLTHStoreDemo {
    nonisolated static let isActive: Bool = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--athlth-store-demo") &&
            arguments.contains("--athlth-compatibility-preview")
    }()
    /// Opens Home at the friends and the feed instead of at the top.
    nonisolated static let startsAtFeed = isActive &&
        ProcessInfo.processInfo.arguments.contains("--athlth-store-demo-feed")

    static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    nonisolated static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "A7170000-0000-4000-8000-%012d", number)) ?? UUID()
    }

    nonisolated static let ownerID = id(1)
    static let planID = id(2)

    // MARK: People

    private struct Person {
        let number: Int
        let name: String
        let username: String
        let artwork: String
        /// Left, top and width as shares of the picture width and height.
        let crop: (x: CGFloat, y: CGFloat, width: CGFloat)
    }

    private static let people: [Person] = [
        Person(number: 1, name: "Stian Johansen", username: "stianjohansen", artwork: "GoalRunning", crop: (0.745, 0.055, 0.10)),
        Person(number: 11, name: "Jonas Vik", username: "jonasvik", artwork: "ATHLTHTrackRace", crop: (0.235, 0.04, 0.17)),
        Person(number: 12, name: "Ida Nygård", username: "idanygard", artwork: "ATHLTHStrengthTeam", crop: (0.18, 0.03, 0.26)),
        Person(number: 13, name: "Sara Dahl", username: "saradahl", artwork: "OnboardingHero", crop: (0.44, 0.19, 0.30)),
        Person(number: 14, name: "Henrik Moen", username: "henrikmoen", artwork: "ATHLTHStrengthTeam", crop: (0.70, 0.02, 0.25)),
        Person(number: 15, name: "Maja Strand", username: "majastrand", artwork: "ATHLTHTrackRace", crop: (0.58, 0.04, 0.18)),
        Person(number: 16, name: "Nora Lund", username: "noralund", artwork: "ATHLTHTrailEndurance", crop: (0.53, 0.035, 0.26))
    ]

    static let friendIDs: Set<UUID> = Set(people.dropFirst().map { id($0.number) })
    static let trainingNowIDs: Set<UUID> = [id(11)]
    static let onlineIDs: Set<UUID> = [id(11), id(12), id(13)]

    static let profiles: [SocialProfileCard] = people.map { card($0) }

    private static func card(_ person: Person) -> SocialProfileCard {
        SocialProfileCard(userID: id(person.number), username: person.username, displayName: person.name,
                          bio: nil, avatarURL: nil, profileVisibility: "friends", createdAt: nil, updatedAt: nil)
    }

    private static var avatars: [UUID: UIImage] = [:]

    /// The faces are cut from artwork that is already in the app.
    static func avatar(for userID: UUID) -> UIImage? {
        guard isActive else { return nil }
        if let cached = avatars[userID] { return cached }
        guard let person = people.first(where: { id($0.number) == userID }),
              let source = UIImage(named: person.artwork)?.cgImage else { return nil }
        let width = CGFloat(source.width), height = CGFloat(source.height)
        let side = person.crop.width * width
        guard let face = source.cropping(to: CGRect(x: person.crop.x * width, y: person.crop.y * height,
                                                    width: side, height: side)) else { return nil }
        let image = UIImage(cgImage: face)
        avatars[userID] = image
        return image
    }

    static var ownProfile: UserProfile {
        UserProfile(id: ownerID, userID: ownerID, username: "stianjohansen", displayName: "Stian Johansen",
                    bio: tr("Running and strength", "Løping og styrke"), avatarURL: nil,
                    presence: TrainingPresence(state: .available, workoutTitle: nil, startedAt: nil, visibility: .friends))
    }

    // MARK: Days

    private static var calendar: Calendar {
        var value = Calendar.current
        value.firstWeekday = 2
        return value
    }
    private static let now = Date()
    private static var today: Date { calendar.startOfDay(for: now) }
    private static var monday: Date { calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today }

    private static func date(week: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
        let start = calendar.date(byAdding: .day, value: week * 7 + day - 1, to: monday) ?? monday
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
    }

    /// Today's workout must still lie ahead, whatever time the pictures are taken.
    private static var nextStart: Date {
        if calendar.component(.hour, from: now) < 17 {
            return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: today) ?? now
        }
        let later = calendar.date(bySettingHour: 23, minute: 45, second: 0, of: today) ?? now
        return min(later, now.addingTimeInterval(3600))
    }

    // MARK: Training plan

    private static let firstPlanWeek = -3

    private static func sessionID(week: Int, day: Int) -> UUID {
        id(1000 + (week - firstPlanWeek) * 10 + day)
    }

    private static func workoutID(week: Int, day: Int) -> UUID {
        id(5000 + (week + 12) * 10 + day)
    }

    private static func exercise(_ number: Int, _ name: String, _ muscles: [String], sets: Int, reps: Int,
                                 weight: Double) -> PlannedExercise {
        PlannedExercise(id: id(3000 + number), exerciseID: nil,
                        embeddedExercise: ExerciseSnapshot(name: name, instructions: [], primaryMuscles: muscles,
                                                           equipment: [], imageURL: nil),
                        sets: sets, reps: reps, targetWeightKilograms: weight, targetRPE: nil,
                        restSeconds: 90, notes: nil)
    }

    /// The strength workout shown while it is being recorded.
    static var strengthSession: PlannedSession {
        planned(id(8_200), tr("Chest and triceps", "Bryst og triceps"), .strength, start: now, minutes: 55, exercises: [
            exercise(11, "Bench Press", ["chest"], sets: 4, reps: 8, weight: 80),
            exercise(12, "Incline Dumbbell Bench Press", ["chest"], sets: 3, reps: 10, weight: 26),
            exercise(13, "Shoulder Press", ["shoulders"], sets: 3, reps: 10, weight: 18),
            exercise(14, "Plank", ["abdominals"], sets: 3, reps: 12, weight: 0)
        ])
    }

    private static var intervalBlocks: [WorkoutTemplateBlock] {
        func run(_ sequence: Int, _ title: String, _ seconds: TimeInterval, _ phase: WorkoutPhaseKind) -> WorkoutTemplateBlock {
            WorkoutTemplateBlock(sequence: sequence, kind: .run, title: title, exerciseSlug: nil,
                                 distanceMeters: nil, repetitions: nil, durationSeconds: seconds,
                                 targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: phase)
        }
        var blocks = [run(1, tr("Warm-up", "Oppvarming"), 600, .warmup)]
        let group = id(4000)
        for round in 0..<4 {
            var effort = run(blocks.count + 1, tr("Run", "Løp"), 240, .main)
            effort.groupID = group
            effort.groupKind = .intervals
            effort.groupRounds = 1
            blocks.append(effort)
            if round < 3 {
                var recovery = effort
                recovery.editorDragID = UUID()
                recovery.sequence = blocks.count + 1
                recovery.durationSeconds = 180
                blocks.append(ATHLTHActiveRecovery.convert(recovery, active: true))
            }
        }
        blocks.append(run(blocks.count + 1, tr("Cool-down", "Nedjogg"), 300, .cooldown))
        return blocks
    }

    private static func planned(_ identifier: UUID, _ title: String, _ kind: WorkoutKind, start: Date,
                                minutes: Int, kilometers: Double? = nil,
                                exercises: [PlannedExercise] = []) -> PlannedSession {
        PlannedSession(id: identifier, title: title, kind: kind, scheduledStart: start, durationMinutes: minutes,
                       targetDistanceKilometers: kilometers, targetPaceSecondsPerKilometer: nil, routeID: nil,
                       exercises: exercises, notes: nil)
    }

    /// Today is always the interval session, so Home and Watch show the same workout.
    private static func session(week: Int, day: Int) -> PlannedSession? {
        let identifier = sessionID(week: week, day: day)
        let start = date(week: week, day: day, hour: 18)
        if calendar.isDate(start, inSameDayAs: now) {
            var session = planned(identifier, tr("Intervals", "Intervaller"), .running,
                                  start: nextStart, minutes: 40, kilometers: 7)
            session.workoutBlocks = intervalBlocks
            return session
        }
        switch day {
        case 1:
            return planned(identifier, tr("Easy run", "Rolig løpetur"), .running, start: start, minutes: 45, kilometers: 7)
        case 2:
            return planned(identifier, tr("Upper body", "Overkropp"), .strength, start: start, minutes: 50, exercises: [
                exercise(1, "Bench Press", ["chest"], sets: 4, reps: 8, weight: 50),
                exercise(2, "Seated Cable Row", ["back"], sets: 4, reps: 10, weight: 45),
                exercise(3, "Shoulder Press", ["shoulders"], sets: 3, reps: 10, weight: 14)
            ])
        case 3:
            return planned(identifier, tr("Walk in the woods", "Tur i skogen"), .walking, start: start, minutes: 60, kilometers: 5)
        case 4:
            return planned(identifier, tr("Tempo run", "Tempoløp"), .running, start: start, minutes: 40, kilometers: 7)
        case 5:
            return planned(identifier, tr("Legs and core", "Bein og kjerne"), .strength, start: start, minutes: 50, exercises: [
                exercise(4, "Squat", ["quadriceps"], sets: 4, reps: 6, weight: 70),
                exercise(5, "Romanian Deadlift", ["hamstrings"], sets: 3, reps: 8, weight: 60),
                exercise(6, "Plank", ["abdominals"], sets: 3, reps: 1, weight: 0)
            ])
        case 6:
            return planned(identifier, tr("Long run", "Langtur"), .running,
                           start: date(week: week, day: day, hour: 10), minutes: 85, kilometers: 14)
        default:
            return nil
        }
    }

    static var plan: TrainingPlan {
        let weeks = (0..<10).map { index -> TrainingPlanWeek in
            TrainingPlanWeek(id: id(200 + index), weekNumber: index + 1,
                             title: tr("Week \(index + 1)", "Uke \(index + 1)"),
                             days: (1...7).compactMap { day in
                                 session(week: index + firstPlanWeek, day: day).map {
                                     TrainingPlanDay(id: id(300 + index * 10 + day), dayIndex: day, title: "", sessions: [$0])
                                 }
                             })
        }
        return TrainingPlan(id: planID, ownerID: ownerID, title: tr("Stronger 10K", "Sterkere 10 km"),
                            summary: "", visibility: .privateOnly, version: 1, weeks: weeks, tags: [],
                            createdAt: now, updatedAt: now, startDate: date(week: firstPlanWeek, day: 1, hour: 0),
                            endDate: date(week: firstPlanWeek + 9, day: 7, hour: 0))
    }

    /// The same plan, starting next Monday, for the pages of the wizard.
    static var nextPlan: TrainingPlan {
        var value = plan
        value.startDate = date(week: 1, day: 1, hour: 0)
        value.endDate = date(week: 10, day: 7, hour: 0)
        return value
    }

    /// Every planned workout before today, with the recording that belongs to it.
    static var completedSessions: [(session: UUID, workout: UUID)] {
        var result: [(session: UUID, workout: UUID)] = []
        for week in firstPlanWeek...0 {
            for day in 1...6 where date(week: week, day: day, hour: 0) < today {
                result.append((session: sessionID(week: week, day: day), workout: workoutID(week: week, day: day)))
            }
        }
        return result
    }

    // MARK: Health

    static var workouts: [WorkoutSummary] {
        var result: [WorkoutSummary] = []
        for week in -11...0 {
            for day in 1...6 where date(week: week, day: day, hour: 0) < today {
                let change = Double((week * 7 + day * 3 + 100) % 5) - 2
                let start = date(week: week, day: day, hour: day == 6 ? 10 : 18, minute: 4)
                func add(_ activity: WorkoutActivity, _ minutes: Double, _ kilometers: Double?, _ calories: Double, _ pulse: Double) {
                    result.append(WorkoutSummary(demoID: workoutID(week: week, day: day), activity: activity, start: start,
                                                 minutes: minutes, kilometers: kilometers, calories: calories, pulse: pulse))
                }
                switch day {
                case 1: add(.running, 43 + change, 7.1 + change * 0.2, 468, 142)
                case 2: add(.strength, 51 + change, nil, 312, 118)
                case 3: add(.walking, 58 + change, 4.9 + change * 0.1, 241, 101)
                case 4: add(.running, 39 + change, 6.9 + change * 0.2, 455, 158)
                case 5: add(.strength, 48 + change, nil, 334, 121)
                default: add(.running, 84 + change, 13.8 + change * 0.3, 902, 146)
                }
            }
        }
        return result.sorted { $0.startDate > $1.startDate }
    }

    static var activeDays: [Date] {
        Set(workouts.map { calendar.startOfDay(for: $0.startDate) }).sorted()
    }

    static var sleep: SleepSummary {
        SleepSummary(totalAsleep: 7 * 3600 + 42 * 60, core: 4 * 3600 + 21 * 60, deep: 72 * 60, rem: 129 * 60,
                     awake: 14 * 60, sleepStart: today.addingTimeInterval(-64 * 60),
                     sleepEnd: today.addingTimeInterval(6 * 3600 + 52 * 60))
    }

    static var heart: HeartSummary {
        HeartSummary(latestHeartRate: 58, latestHeartRateDate: now, restingHeartRate: 49, restingHeartRateDate: now,
                     hrvMilliseconds: 68, hrvDate: now)
    }

    static var training: TrainingHealthSummary {
        var value = TrainingHealthSummary()
        value.stepsToday = 8_432
        value.activeEnergyKilocaloriesToday = 412
        value.exerciseMinutesToday = 38
        value.vo2Max = 47.2
        value.respiratoryRate = 14.1
        return value
    }

    static var recovery: RecoveryReadinessSummary {
        RecoveryReadinessSummary(
            score: 86, state: .ready,
            detail: tr("You slept well and your recovery is above your normal level.",
                       "Du har sovet godt, og restitusjonen er over det som er normalt for deg."),
            baselineDays: 28, averageSleepDuration: 7.3 * 3600, baselineHRVMilliseconds: 62, baselineRestingHeartRate: 51)
    }

    private static func recentDays(_ values: [Double]) -> [(date: Date, value: Double)] {
        var result: [(date: Date, value: Double)] = []
        for (index, value) in values.enumerated() {
            let day = calendar.date(byAdding: .day, value: index - values.count + 1, to: today) ?? today
            result.append((date: day, value: value))
        }
        return result
    }

    static var steps: [ATHLTHInsightHealthDay] {
        recentDays([7120, 9380, 6240, 8110, 10240, 5980, 7450, 9020, 8760, 10480, 7930, 9870, 11240, 8432])
            .map { ATHLTHInsightHealthDay(date: $0.date, value: $0.value) }
    }

    static var recoveryTrend: RecoveryTrendSnapshot {
        let hours: [Double] = [7.1, 6.8, 7.4, 7.0, 7.6, 7.2, 6.9, 7.3, 7.6, 7.2, 7.8, 7.4, 7.5, 7.7]
        let variability: [Double] = [60, 58, 63, 61, 59, 62, 64, 63, 66, 62, 67, 65, 64, 68]
        let minutes: [Double] = [45, 50, 60, 40, 50, 85, 0, 43, 51, 58, 39, 48, 84, 0]
        let days = recentDays(hours).enumerated().map { index, day in
            RecoveryTrendDay(date: day.date, sleepDuration: day.value * 3600, hrvMilliseconds: variability[index],
                             restingHeartRate: 51 - Double(index % 3), respiratoryRate: 14.1, trainingMinutes: minutes[index])
        }
        return RecoveryTrendSnapshot(days: days, trainingLoad: RecoveryTrainingLoadSummary(
            acuteMinutes: 323, chronicWeeklyAverageMinutes: 305, strengthMinutes: 99, runningMinutes: 166, walkingMinutes: 58))
    }

    /// Totals for the insights page, counted from the same invented workouts.
    static func progress(from start: Date, to end: Date, previousStart: Date, previousEnd: Date) -> HealthProgressSnapshot {
        func part(_ from: Date, _ until: Date) -> [WorkoutSummary] {
            workouts.filter { $0.startDate >= from && $0.startDate < until }
        }
        let current = part(start, end), previous = part(previousStart, previousEnd)
        var buckets: [HealthProgressBucket] = []
        var week = start
        while week < end, buckets.count < 60 {
            let next = min(calendar.date(byAdding: .day, value: 7, to: week) ?? end, end)
            let recorded = part(week, next)
            buckets.append(HealthProgressBucket(
                startDate: week, endDate: next, workoutCount: recorded.count,
                averageDailySteps: 8_300 + Double(buckets.count) * 290, averageSleepDuration: 7.2 * 3600 + Double(buckets.count) * 300,
                trainingDuration: recorded.reduce(0) { $0 + $1.duration },
                workoutDistanceMeters: recorded.reduce(0) { $0 + ($1.distanceMeters ?? 0) }))
            week = next
        }
        return HealthProgressSnapshot(
            startDate: start, endDate: end, workoutCount: current.count, totalSteps: 252_000, averageDailySteps: 9_010,
            averageSleepDuration: 7.4 * 3600, trainingDuration: current.reduce(0) { $0 + $1.duration },
            workoutDistanceMeters: current.reduce(0) { $0 + ($1.distanceMeters ?? 0) },
            activeWorkoutDays: Set(current.map { calendar.startOfDay(for: $0.startDate) }).sorted(), buckets: buckets,
            previousWorkoutCount: previous.count, previousTotalSteps: 233_000, previousAverageDailySteps: 8_330,
            previousAverageSleepDuration: 7.1 * 3600, previousTrainingDuration: previous.reduce(0) { $0 + $1.duration },
            previousWorkoutDistanceMeters: previous.reduce(0) { $0 + ($1.distanceMeters ?? 0) })
    }

    static func sharePayload(_ route: [CLLocation]) -> ATHLTHWorkoutSharePayload {
        let kilometers = Double(max(route.count - 1, 0)) / 100
        let summary = WorkoutSummary(demoID: id(9000), activity: .running, start: now.addingTimeInterval(-3_600),
                                     minutes: kilometers * 5.3, kilometers: kilometers, calories: 402, pulse: 151, indoor: false)
        return ATHLTHWorkoutSharePayload(workout: SocialPublishableWorkout(summary: summary),
                                         shareRoute: ATHLTHShareRoute(route), elevationGain: 64)
    }

    // MARK: Profile

    static var profileLayout: ATHLTHProfileLayout {
        ATHLTHProfileLayout(
            order: [.trophies, .records, .trainingProfile, .mostTrained, .clubs, .workouts, .competitions, .gear, .moments, .activity, .pets],
            hidden: [.gear, .moments, .activity, .pets])
    }

    static var stats: ProfilePerformanceStats {
        ProfilePerformanceStats(
            fastestOneKilometer: nil, fastestFiveKilometers: nil, fastestMarathon: nil,
            longestWorkoutDuration: 7_020, longestWorkoutDate: now, longestWorkoutActivity: .running,
            longestWorkoutDistanceMeters: 21_100, longestWorkoutDistanceDate: now, longestWorkoutDistanceActivity: .running,
            longestRunMeters: 21_100, longestRunDate: now,
            totalWorkoutCount: 214, totalTrainingDuration: 186 * 3600, totalRunningDistanceMeters: 1_142_000)
    }

    static let showcase: [ATHLTHShowcaseItem] = [
        .record(.fastest5K), .record(.fastest10K), .record(.longestRun), .record(.strengthBackSquat)
    ]
    static var recordValues: [ProfileFeaturedRecordKind: String] {
        [.fastest5K: "22:41", .fastest10K: "47:18", .longestRun: ATHLTHMetricText.kilometers(21.1), .strengthBackSquat: "95 kg"]
    }

    static var trainingProfile: ATHLTHDigitalTrainingProfile.Snapshot {
        let scores: [(ATHLTHDigitalTrainingProfile.Axis, Int)] = [
            (.endurance, 78), (.speed, 64), (.strength, 71), (.recovery, 86), (.continuity, 92), (.balance, 69)
        ]
        return ATHLTHDigitalTrainingProfile.Snapshot(
            metrics: scores.map { ATHLTHDigitalTrainingProfile.Metric(axis: $0.0, score: $0.1, evidence: "") },
            activityShares: ATHLTHDigitalTrainingProfile.activityShares(workouts))
    }

    static var mostTrained: [ATHLTHProfileHighlights.TrainedItem] {
        [(tr("Squat", "Knebøy"), 46), (tr("Bench press", "Benkpress"), 41), (tr("Intervals", "Intervaller"), 34),
         (tr("Pull-ups", "Kroppsheving"), 28), (tr("Plank", "Planke"), 25)].enumerated().map { index, item in
            ATHLTHProfileHighlights.TrainedItem(id: "demo-\(index)", title: item.0, kind: .exercise, count: item.1, lastCompleted: now)
        }
    }

    static var clubs: [ATHLTHProfileClubRow] {
        [("Fjordløperne", "owner"), ("Styrkelaget", "member"), ("Morgenløpet", "member")].enumerated().map { index, item in
            ATHLTHProfileClubRow(group: CommunityGroupRecord(
                id: id(9_100 + index), creatorID: ownerID, name: item.0, summary: "", locationName: "Oslo", visibility: "public",
                imageURL: nil, headerImageURL: nil, featuredChallengeID: nil, joinMode: "open", membersCanCreateContent: true,
                createdAt: now, updatedAt: now), role: item.1)
        }
    }

    static let competitions = ATHLTHProfileHighlights.CompetitionSnapshot(wins: 7, draws: 1, losses: 2, uniqueOpponents: 6)

    // MARK: Feed

    /// The athlete's own shared workouts, shown on the profile.
    static var ownFeed: [SocialFeedItem] {
        [
            post(11, by: 1, daysAgo: 2, hour: 18, minute: 4, title: tr("Evening run", "Kveldstur"), metadata: [
                "kind": "running", "duration_seconds": "2590", "distance_meters": "8140", "is_indoor": "false"
            ], likedBy: [11, 12, 13, 15, 16]),
            post(12, by: 1, daysAgo: 4, hour: 17, minute: 40, title: tr("Upper body", "Overkropp"), metadata: [
                "kind": "strength", "duration_seconds": "3060", "muscle_groups": "chest|back|shoulders",
                "exercise_count": "6", "volume_kg": "6120"
            ], likedBy: [12, 14]),
            post(13, by: 1, daysAgo: 6, hour: 10, minute: 15, title: tr("Long run", "Langtur"), metadata: [
                "kind": "running", "duration_seconds": "5040", "distance_meters": "14200", "is_indoor": "false"
            ], likedBy: [11, 13, 15])
        ].compactMap { $0 }
    }

    private static func post(_ number: Int, by person: Int, daysAgo: Int, hour: Int, minute: Int, title: String, metadata: [String: String],
              likedBy: [Int]) -> SocialFeedItem? {
        guard let actor = people.first(where: { $0.number == person }) else { return nil }
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
        let created = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        let activity = SocialActivityRecord(id: id(7000 + number), actorID: id(person), kind: "workout", title: title,
                                            subtitle: nil, metadata: metadata, visibility: "friends", eventKey: nil,
                                            workoutSessionID: nil, createdAt: created)
        let reactions = likedBy.map {
            SocialActivityReactionRecord(id: id(70_000 + number * 100 + $0), activityID: activity.id, userID: id($0),
                                         reaction: .heart, createdAt: created)
        }
        return SocialFeedItem(activity: activity, actor: card(actor), reactions: reactions)
    }

    static var feed: [SocialFeedItem] {
        return [
            post(1, by: 15, daysAgo: 1, hour: 19, minute: 12, title: tr("Track night", "Kveld på banen"), metadata: [
                "kind": "running", "duration_seconds": "2592", "distance_meters": "8210", "is_indoor": "false"
            ], likedBy: [1, 11, 13, 16]),
            post(2, by: 12, daysAgo: 1, hour: 17, minute: 5, title: tr("Push day", "Bryst og triceps"), metadata: [
                "kind": "strength", "duration_seconds": "3120", "muscle_groups": "chest|triceps|shoulders",
                "exercise_count": "6", "volume_kg": "5840"
            ], likedBy: [1, 13, 15]),
            post(3, by: 13, daysAgo: 1, hour: 8, minute: 20, title: tr("Morning walk", "Morgentur"), metadata: [
                "kind": "walking", "duration_seconds": "3480", "distance_meters": "5120", "is_indoor": "false"
            ], likedBy: [11, 12])
        ].compactMap { $0 }
    }
}

extension WorkoutSummary {
    fileprivate init(demoID: UUID, activity: WorkoutActivity, start: Date, minutes: Double, kilometers: Double?,
                     calories: Double, pulse: Double, indoor: Bool? = nil) {
        id = demoID
        self.activity = activity
        startDate = start
        endDate = start.addingTimeInterval(minutes * 60)
        duration = minutes * 60
        distanceMeters = kilometers.map { $0 * 1000 }
        activeEnergyKilocalories = calories
        isIndoor = indoor ?? (activity == .strength)
        averageHeartRate = pulse
        maximumHeartRate = pulse + 24
    }
}
#endif

/// Lets shared code ask without its own simulator check. Always false on a device.
enum ATHLTHStoreDemoGate {
    static var isActive: Bool {
        #if targetEnvironment(simulator)
        return ATHLTHStoreDemo.isActive
        #else
        return false
        #endif
    }
}
