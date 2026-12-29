import Foundation
import UserNotifications

/// The reminders an athlete can choose between, with one name everywhere.
enum PlannedWorkoutReminderChoice {
    static let dayBefore = 1_440
    static let all = [0, 15, 30, 60, 120, dayBefore]

    static func title(_ minutes: Int) -> String {
        switch minutes {
        case ..<1: return ATHLTHLocalization.choose(english: "Off", norwegian: "Av")
        case 60: return ATHLTHLocalization.choose(english: "1 hour before", norwegian: "1 time før")
        case 120: return ATHLTHLocalization.choose(english: "2 hours before", norwegian: "2 timer før")
        case dayBefore: return ATHLTHLocalization.choose(english: "The day before", norwegian: "Dagen før")
        default: return ATHLTHLocalization.choose(english: "\(minutes) min before", norwegian: "\(minutes) min før")
        }
    }

    /// A reminder whose time has already passed is never delivered.
    static func isTooLate(_ minutes: Int, start: Date, now: Date = Date()) -> Bool {
        minutes > 0 && start.addingTimeInterval(-TimeInterval(minutes * 60)) <= now
    }

    static func notificationTitle(_ minutes: Int) -> String {
        minutes >= dayBefore
            ? ATHLTHLocalization.choose(english: "Remember your workout tomorrow", norwegian: "Husk økten i morgen")
            : ATHLTHLocalization.choose(english: "Your workout starts soon", norwegian: "Treningsøkten starter snart")
    }

    static func notificationBody(_ minutes: Int, workoutTitle: String, start: Date) -> String {
        guard minutes >= dayBefore else { return workoutTitle }
        let time = start.formatted(date: .omitted, time: .shortened)
        return workoutTitle + " · " + ATHLTHLocalization.choose(english: "at \(time)", norwegian: "kl. \(time)")
    }
}

/// Device-local training reminders. No workout or location data is uploaded.
enum PlannedWorkoutReminderScheduler {
    private static func identifier(for workoutID: UUID) -> String {
        "athlth.plannedWorkout.reminder.\(workoutID.uuidString)"
    }

    static func cancel(_ workoutID: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [identifier(for: workoutID)]
        )
    }

    private static func delayedIdentifier(for id: UUID) -> String {
        "athlth.plannedWorkout.delayedStart.\(id.uuidString)"
    }

    static func cancelDelayedStart(_ id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [delayedIdentifier(for: id)]
        )
    }

    /// iOS will not start a background HealthKit workout on a local timer.
    /// A notification invites the athlete to return if ATHLTH is suspended.
    static func scheduleDelayedStart(
        _ workout: PlannedSession, after seconds: TimeInterval
    ) {
        cancelDelayedStart(workout.id)
        guard seconds >= 1 else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            var authorized = status == .authorized || status == .provisional
                || status == .ephemeral
            if status == .notDetermined {
                authorized = (try? await center.requestAuthorization(
                    options: [.alert, .sound]
                )) ?? false
            }
            guard authorized else { return }
            let notification = UNMutableNotificationContent()
            notification.title = ATHLTHLocalization.choose(
                english: "Ready to start your workout?",
                norwegian: "Klar for å starte treningsøkten?"
            )
            notification.body = workout.title
            notification.sound = .default
            notification.userInfo = ["planned_workout_id": workout.id.uuidString]
            let request = UNNotificationRequest(
                identifier: delayedIdentifier(for: workout.id),
                content: notification,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, seconds), repeats: false
                )
            )
            try? await center.add(request)
        }
    }

    static func sync(_ workout: PlannedSession) {
        cancel(workout.id)
        guard let date = workout.scheduledStart,
              let minutes = workout.reminderMinutesBefore,
              minutes > 0
        else { return }

        let fireDate = date.addingTimeInterval(-TimeInterval(minutes * 60))
        guard fireDate > Date() else { return }

        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            var authorized = settings.authorizationStatus == .authorized ||
                settings.authorizationStatus == .provisional ||
                settings.authorizationStatus == .ephemeral
            if settings.authorizationStatus == .notDetermined {
                authorized = (try? await center.requestAuthorization(
                    options: [.alert, .sound, .badge]
                )) ?? false
            }
            guard authorized else { return }

            let content = UNMutableNotificationContent()
            content.title = PlannedWorkoutReminderChoice.notificationTitle(minutes)
            content.body = PlannedWorkoutReminderChoice.notificationBody(
                minutes, workoutTitle: workout.title, start: date
            )
            content.sound = .default
            content.userInfo = ["planned_workout_id": workout.id.uuidString]
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: fireDate
            )
            let request = UNNotificationRequest(
                identifier: identifier(for: workout.id),
                content: content,
                trigger: UNCalendarNotificationTrigger(
                    dateMatching: components, repeats: false
                )
            )
            try? await center.add(request)
        }
    }
}
