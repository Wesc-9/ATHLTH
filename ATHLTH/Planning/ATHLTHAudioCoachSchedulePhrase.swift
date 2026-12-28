import Foundation

/// "When is this read out?" in words, built from the values the athlete set.
enum ATHLTHAudioCoachSchedulePhrase {
    private static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    static func distance(meters: Double) -> String {
        let value = meters < 1_000
            ? String(Int(meters.rounded())) + " m"
            : (meters / 1_000).formatted(.number.precision(.fractionLength(0...2))) + " km"
        return tr("every ", "hver ") + value
    }

    static func time(seconds: Int) -> String {
        if seconds == 60 { return tr("every minute", "hvert minutt") }
        if seconds > 60 && seconds.isMultiple(of: 60) {
            let minutes = seconds / 60
            return tr("every \(minutes) minutes", "hvert \(minutes). minutt")
        }
        if seconds < 60 { return tr("every \(seconds) seconds", "hvert \(seconds). sekund") }
        return tr("every \(seconds / 60) min \(seconds % 60) s", "hver \(seconds / 60) min \(seconds % 60) s")
    }

    static func sentence(_ subject: String, _ when: String) -> String {
        tr("Reads ", "Opplest ") + subject.lowercased() + " " + when
    }

    static func rule(_ trigger: ATHLTHAudioCoachRule.Trigger, interval: Int, subject: String) -> String {
        switch trigger {
        case .distance: return sentence(subject, distance(meters: Double(interval)))
        case .time: return sentence(subject, time(seconds: interval))
        default: return tr("Reads ", "Opplest ") + subject.lowercased() + " · " + trigger.summary(interval: interval)
        }
    }

    static func preview(_ trigger: ATHLTHAudioCoachRule.Trigger, interval: Int) -> String {
        switch trigger {
        case .distance: return tr("Read out ", "Leses opp ") + distance(meters: Double(min(max(interval, 100), 42_000)))
        case .time: return tr("Read out ", "Leses opp ") + time(seconds: min(max(interval, 15), 7_200))
        default: return trigger.summary(interval: interval)
        }
    }

    static func option(_ option: ATHLTHAudioCoachOption, in draft: AudioCoachDraft) -> String {
        let everyDistance = distance(meters: draft.distanceIntervalKilometers * 1_000)
        let everyTime = time(seconds: draft.timeIntervalSeconds)
        switch option {
        case .distanceUpdates: return sentence(tr("distance", "distanse"), everyDistance)
        case .timedUpdates: return sentence(tr("time", "tid"), everyTime)
        case .distance, .elapsedTime, .averagePace, .clockTime, .heartRate, .remainingStepTime,
             .remainingStepDistance, .routeRemaining, .routeETA:
            var when: [String] = []
            if draft.distanceTriggerEnabled { when.append(everyDistance) }
            if draft.timeTriggerEnabled { when.append(everyTime) }
            guard !when.isEmpty else { return option.detail(in: draft) }
            return sentence(option.title, when.joined(separator: tr(" and ", " og ")))
        case .currentZone:
            return sentence(option.title, time(seconds: draft.smartPrompts.measuredZoneAnnouncementIntervalSeconds ?? 180))
        case .workoutStart: return tr("Read out when the workout starts", "Opplest når økten starter")
        case .pauseResume: return tr("Read out when you pause and resume", "Opplest ved pause og fortsett")
        case .workoutFinish: return tr("Read out when the workout is done", "Opplest når økten er fullført")
        case .currentStep: return tr("Read out when a new interval starts", "Opplest når et nytt intervall starter")
        default: return option.detail(in: draft)
        }
    }
}
