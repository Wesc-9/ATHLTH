import Foundation

/// "When is this read out?" in words, built from the values the athlete set.
enum ATHLTHAudioCoachSchedulePhrase {
    private static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    /// Decimal separator follows the app language, not only the phone region.
    private static var locale: Locale {
        Locale(identifier: tr("en_US", "nb_NO"))
    }

    static func distance(meters: Double) -> String {
        if meters == 1_000 { return tr("every kilometre", "hver kilometer") }
        if meters < 1_000 {
            let value = Int(meters.rounded())
            return tr("every \(value) m", "hver \(value). meter")
        }
        let value = (meters / 1_000).formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        return meters.truncatingRemainder(dividingBy: 1_000) == 0
            ? tr("every \(value) km", "hver \(value). kilometer")
            : tr("every \(value) km", "hver \(value) km")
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

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Amount of time, without "every": "10 sekunder", "5 minutter".
    private static func duration(_ seconds: Int) -> String {
        if seconds >= 60 && seconds.isMultiple(of: 60) {
            let minutes = seconds / 60
            return minutes == 1 ? tr("1 minute", "1 minutt") : tr("\(minutes) minutes", "\(minutes) minutter")
        }
        if seconds > 60 { return "\(seconds / 60) min \(seconds % 60) s" }
        return tr("\(seconds) seconds", "\(seconds) sekunder")
    }

    static func when(_ trigger: ATHLTHAudioCoachRule.Trigger, interval: Int) -> String {
        let value = ATHLTHAudioCoachRule(trigger: trigger, metric: .motivation, interval: interval).validatedInterval
        let pace = String(format: "%d:%02d min/km", value / 60, value % 60)
        let meters = value < 1_000 ? "\(value) m"
            : (Double(value) / 1_000).formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + " km"
        switch trigger {
        case .distance: return distance(meters: Double(value))
        case .time: return time(seconds: value)
        case .randomMotivation: return tr("about ", "omtrent ") + time(seconds: value)
        case .nearFinishTime: return tr("with \(duration(value)) left", "når det er \(duration(value)) igjen")
        case .nearFinishDistance: return tr("with \(meters) left", "når det er \(meters) igjen")
        case .workoutTimeProgress: return tr("at \(value) % of the workout time", "når \(value) % av tiden er gått")
        case .workoutDistanceProgress: return tr("at \(value) % of the workout distance", "når \(value) % av distansen er unnagjort")
        case .stepTimeProgress: return tr("at \(value) % of each step", "når du er \(value) % inn i hver deløkt")
        case .ghostAhead: return tr("when you move ahead of Ghost", "når du kommer foran Ghost")
        case .ghostBehind: return tr("when you fall behind Ghost", "når du faller bak Ghost")
        case .lastStrengthSet: return tr("before the last set of the workout", "før øktens siste sett")
        case .lastExerciseSet: return tr("before the last set of an exercise", "før siste sett i øvelsen")
        case .cadenceBelow: return tr("when cadence is below \(value)", "når stegfrekvensen er under \(value)")
        case .cadenceAbove: return tr("when cadence is above \(value)", "når stegfrekvensen er over \(value)")
        case .strengthSetCompleted:
            return value == 1 ? tr("after every set", "etter hvert sett")
                : tr("after every \(value) sets", value == 2 ? "etter annethvert sett" : "etter hvert \(value). sett")
        case .strengthRestEnding: return tr("\(duration(value)) before rest ends", "\(duration(value)) før pausen er ferdig")
        case .strengthProgressConfirmed: return tr("when strength progress is confirmed", "når styrkefremgang er bekreftet")
        case .slowerThanPreviousWorkout: return tr("if you are slower than a previous run", "når du ligger bak en tidligere økt")
        case .elevationGain: return tr("every \(value) m of climbing", "hver \(value). høydemeter")
        case .uphillDetected: return tr("when you run uphill", "når du løper oppover")
        case .heartRateAbove: return tr("when heart rate is above \(value)", "når pulsen er over \(value)")
        case .heartRateBelow: return tr("when heart rate is below \(value)", "når pulsen er under \(value)")
        case .zoneEnter: return tr("when you enter zone \(value)", "når du går inn i pulssone \(value)")
        case .zoneExit: return tr("when you leave zone \(value)", "når du går ut av pulssone \(value)")
        case .zoneBelow: return tr("when you are below zone \(value)", "når du er under pulssone \(value)")
        case .plannedZoneBelow: return tr("when below the workout's target zone", "når du er under øktens målsone")
        case .plannedZoneOutside: return tr("when outside the workout's target zone", "når du er utenfor øktens målsone")
        case .plannedZoneBackInTarget: return tr("when back in the target zone", "når du er tilbake i målsonen")
        case .paceFasterOverall: return tr("when average pace is faster than \(pace)", "når snittempoet er raskere enn \(pace)")
        case .paceFasterLastKilometer: return tr("when the last km is faster than \(pace)", "når siste km er raskere enn \(pace)")
        case .paceFasterThanTarget: return tr("when faster than target pace", "når du er raskere enn målfart")
        case .paceSlowerThanTarget: return tr("when slower than target pace", "når du er saktere enn målfart")
        case .paceBackInTarget: return tr("when back at target pace", "når du er tilbake på målfart")
        case .personalRecordConfirmed: return tr("when a personal record is confirmed", "når en personlig rekord er bekreftet")
        case .workoutStart: return tr("when the workout starts", "når økten starter")
        case .effortStart: return tr("when an effort starts", "når et drag starter")
        case .effortEnd: return tr("when an effort ends", "når et drag er ferdig")
        case .recoveryStart: return tr("when recovery starts", "når pausen starter")
        case .recoveryEnd: return tr("when recovery ends", "når pausen er ferdig")
        case .activeRecoveryStart: return tr("when active recovery starts", "når aktiv pause starter")
        case .activeRecoveryEnd: return tr("when active recovery ends", "når aktiv pause er ferdig")
        case .warmupStart: return tr("when the warm-up starts", "når oppvarmingen starter")
        case .warmupEnd: return tr("when the warm-up ends", "når oppvarmingen er ferdig")
        case .mainStart: return tr("when the main part starts", "når hoveddelen starter")
        case .mainEnd: return tr("when the main part ends", "når hoveddelen er ferdig")
        case .cooldownStart: return tr("when the cool-down starts", "når nedjoggingen starter")
        case .cooldownEnd: return tr("when the cool-down ends", "når nedjoggingen er ferdig")
        case .stepStart: return tr("when each step starts", "når hver deløkt starter")
        case .stepEnd: return tr("when each step ends", "når hver deløkt er ferdig")
        case .beforeNextStep: return tr("\(duration(value)) before the next step", "\(duration(value)) før neste deløkt")
        case .beforeEffort: return tr("\(duration(value)) before each effort", "\(duration(value)) før hvert drag")
        case .beforeMain: return tr("\(duration(value)) before the main part", "\(duration(value)) før hoveddelen")
        case .beforeCooldown: return tr("\(duration(value)) before the cool-down", "\(duration(value)) før nedjogging")
        }
    }

    static func rule(_ rule: ATHLTHAudioCoachRule) -> String {
        if let before = rule.beforeEndSeconds {
            return tr("With \(duration(before)) left", "Når det er \(duration(before)) igjen")
        }
        return preview(rule.trigger, interval: rule.interval)
    }

    static func preview(_ trigger: ATHLTHAudioCoachRule.Trigger, interval: Int) -> String {
        capitalized(when(trigger, interval: interval))
    }

    static func option(_ option: ATHLTHAudioCoachOption, in draft: AudioCoachDraft) -> String {
        let everyDistance = distance(meters: draft.distanceIntervalKilometers * 1_000)
        let everyTime = time(seconds: draft.timeIntervalSeconds)
        switch option {
        case .distanceUpdates: return capitalized(everyDistance)
        case .timedUpdates: return capitalized(everyTime)
        case .distance, .elapsedTime, .averagePace, .clockTime, .heartRate, .remainingStepTime,
             .remainingStepDistance, .routeRemaining, .routeETA:
            var when: [String] = []
            if draft.distanceTriggerEnabled { when.append(everyDistance) }
            if draft.timeTriggerEnabled { when.append(everyTime) }
            guard !when.isEmpty else { return option.detail(in: draft) }
            return capitalized(when.joined(separator: tr(" and ", " og ")))
        case .currentZone:
            return capitalized(time(seconds: draft.smartPrompts.measuredZoneAnnouncementIntervalSeconds ?? 180))
        case .workoutStart: return tr("When the workout starts", "Når økten starter")
        case .pauseResume: return tr("When you pause and resume", "Når du pauser og fortsetter")
        case .workoutFinish: return tr("When you finish the workout", "Når økten er fullført")
        case .currentStep: return tr("When a new interval starts", "Når et nytt intervall starter")
        case .motivation:
            return tr("About ", "Omtrent ") + time(seconds: draft.smartPrompts.motivationIntervalSeconds)
        case .randomEncouragement:
            return tr("About ", "Omtrent ") + time(seconds: draft.smartPrompts.randomIntervalSeconds)
        case .targetZoneCoach: return tr("When you leave the target zone", "Når du går ut av målsonen")
        case .adaptiveMotivation: return tr("Adapted to your effort and goals", "Tilpasset innsats og mål")
        case .contextual: return tr("On hills and the final stretch", "I bakker og på siste etappe")
        case .intervalRecoveryCountdown:
            return tr("Countdown before and during interval rest", "Nedtelling før og under intervallpausen")
        case .scopedCountdowns: return tr("Countdown between workout parts", "Nedtelling mellom delene av økten")
        case .landmarks: return tr("When you pass a chosen place", "Når du passerer et valgt sted")
        case .customPhrases: return tr("Surprise encouragement along the way", "Tilfeldig oppmuntring underveis")
        default: return option.detail(in: draft)
        }
    }
}
