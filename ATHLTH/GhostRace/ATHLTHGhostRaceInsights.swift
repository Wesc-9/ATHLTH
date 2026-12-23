import Foundation

/// Plain sentences about how the race was run. Every sentence is based on a
/// measured difference; small or uncertain ones are left out.
enum ATHLTHGhostRaceInsights {
    private static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    static func splitName(_ split: ATHLTHGhostRaceReport.Split, in report: ATHLTHGhostRaceReport) -> String {
        guard let length = report.splits.first?.meters else { return "" }
        if length >= 900 && split.meters >= length * 0.9 { return "km \(split.index)" }
        return "\(distance(split.startMeters))–\(distance(split.endMeters))"
    }

    static func distance(_ meters: Double) -> String {
        meters < 1_000 ? "\(Int(meters.rounded())) m"
            : (meters / 1_000).formatted(.number.precision(.fractionLength(0...2))) + " km"
    }

    static func headline(_ report: ATHLTHGhostRaceReport) -> String {
        switch report.outcome {
        case .ahead: return tr("You were fastest", "Du sprang raskest")
        case .behind: return tr("The ghost was fastest", "Ghosten sprang raskest")
        case .tied: return tr("You were equally fast", "Dere sprang like raskt")
        case .incomplete: return tr("The race was not finished", "Løpet ble ikke fullført")
        }
    }

    static func summary(_ report: ATHLTHGhostRaceReport) -> String {
        let gap = Int(abs(report.gapSeconds).rounded())
        let pace = abs(report.ghostPace - report.runnerPace)
        let paceText = pace.formatted(.number.precision(.fractionLength(pace < 10 ? 1 : 0)))
        let length = distance(report.meters)
        if gap == 0 { return tr("You and the ghost used the same time on \(length).", "Du og ghosten brukte like lang tid på \(length).") }
        let ahead = report.gapSeconds > 0
        let stopped = report.outcome == .incomplete
        let start = stopped ? tr("When you stopped at \(length), you were ", "Da du stoppet etter \(length), lå du ")
            : tr("Over \(length) you were ", "På \(length) var du ")
        if stopped {
            return start + (ahead ? tr("\(gap) seconds ahead.", "\(gap) sekunder foran.") : tr("\(gap) seconds behind.", "\(gap) sekunder bak."))
        }
        return start + (ahead
            ? tr("\(gap) seconds faster. That is \(paceText) seconds per kilometre.", "\(gap) sekunder raskere. Det er \(paceText) sekunder per kilometer.")
            : tr("\(gap) seconds slower. That is \(paceText) seconds per kilometre.", "\(gap) sekunder tregere. Det er \(paceText) sekunder per kilometer."))
    }

    /// Readable in a chat. Only race numbers: no route, place or pulse.
    static func messageDetails(_ report: ATHLTHGhostRaceReport) -> String {
        func result(_ name: String, seconds: Double, pace: Double) -> String {
            let time = ATHLTHGhostDuelState.clock(seconds.rounded())
            return "\(name): \(time) · \(ATHLTHGhostDuelState.pace(pace)) /km"
        }
        var lines: [String] = [distance(report.meters)]
        lines.append(result(tr("Me", "Meg"), seconds: report.runnerSeconds, pace: report.runnerPace))
        lines.append(result("Ghost", seconds: report.ghostSeconds, pace: report.ghostPace))
        // A marathon would fill the whole chat, so long races stay short.
        if (2...15).contains(report.splits.count) {
            lines.append("")
            for split in report.splits { lines.append(messageLine(split, in: report)) }
        }
        return lines.joined(separator: "\n")
    }

    private static func messageLine(_ split: ATHLTHGhostRaceReport.Split, in report: ATHLTHGhostRaceReport) -> String {
        let gain = Int(split.gainSeconds.rounded())
        var sign = ""
        if gain > 0 { sign = "+" } else if gain < 0 { sign = "−" }
        let name = splitName(split, in: report)
        let pace = ATHLTHGhostDuelState.pace(split.runnerPace)
        let unit = tr("sec", "sek")
        return "\(name): \(pace) (\(sign)\(abs(gain)) \(unit))"
    }

    static func sentences(_ report: ATHLTHGhostRaceReport) -> [String] {
        var lines: [String] = []
        if let best = report.bestGain, report.splits.count > 1 {
            let seconds = Int(best.gainSeconds.rounded())
            let name = splitName(best, in: report)
            lines.append(tr("You gained most on \(name): \(seconds) seconds.", "Du hentet mest på \(name): \(seconds) sekunder."))
        }
        if let worst = report.worstLoss, report.splits.count > 1 {
            let seconds = Int(abs(worst.gainSeconds).rounded())
            let name = splitName(worst, in: report)
            lines.append(tr("You lost most on \(name): \(seconds) seconds.", "Du tapte mest på \(name): \(seconds) sekunder."))
        }
        if let half = report.halfwayGap {
            let second = report.gapSeconds - half
            if abs(second) >= 3 || abs(half) >= 3 {
                lines.append(halfText(half, first: true) + " " + halfText(second, first: false))
            }
        }
        if let fastest = report.fastestSplit, let slowest = report.slowestSplit {
            let spread = Int((slowest.runnerPace - fastest.runnerPace).rounded())
            if spread <= 6 {
                lines.append(tr("Your pace was very even: only \(spread) sec/km between your fastest and slowest part.",
                                "Du løp svært jevnt: bare \(spread) sek/km mellom raskeste og tregeste del."))
            } else if spread >= 20 {
                lines.append(tr("Your pace varied by \(spread) sec/km. A more even pace may give a faster time.",
                                "Farten din varierte med \(spread) sek/km. Jevnere fart kan gi bedre tid."))
            }
        }
        if report.splits.count >= 3, report.outcome != .incomplete, let last = report.splits.last {
            let change = report.runnerPace - last.runnerPace
            if change >= 5 {
                lines.append(tr("Strong finish: the last part was \(Int(change.rounded())) sec/km faster than your average.",
                                "Sterk avslutning: siste del gikk \(Int(change.rounded())) sek/km raskere enn snittet ditt."))
            } else if change <= -8 {
                lines.append(tr("You slowed at the end: the last part was \(Int(abs(change).rounded())) sec/km slower than your average.",
                                "Du mistet fart mot slutten: siste del gikk \(Int(abs(change).rounded())) sek/km tregere enn snittet ditt."))
            }
        }
        return lines
    }

    private static func halfText(_ gain: Double, first: Bool) -> String {
        let seconds = Int(abs(gain).rounded())
        let half = first ? tr("the first half", "første halvdel") : tr("the second half", "andre halvdel")
        if seconds < 1 {
            return tr("You matched the ghost in \(half).", "Du holdt følge med ghosten i \(half).")
        }
        return gain > 0 ? tr("You gained \(seconds) seconds in \(half).", "Du hentet \(seconds) sekunder i \(half).")
            : tr("You lost \(seconds) seconds in \(half).", "Du tapte \(seconds) sekunder i \(half).")
    }

    /// One concrete next step. It describes a target, not a fitness verdict.
    static func nextRace(_ report: ATHLTHGhostRaceReport) -> String? {
        func pace(_ value: Double) -> String { GhostTargetPaceFormatter.text(secondsPerKilometer: value) }
        switch report.outcome {
        case .ahead, .tied:
            let next = (report.runnerPace / 5).rounded(.up) * 5 - 5
            guard next >= 120 else { return nil }
            return tr("Want a harder ghost next time? Try \(pace(next)) /km. Your average today was \(pace(report.runnerPace)).",
                      "Vil du ha en tøffere ghost neste gang? Prøv \(pace(next)) /km. Snittet ditt i dag var \(pace(report.runnerPace)).")
        case .behind:
            let missing = report.runnerPace - report.ghostPace
            guard missing >= 0.5 else { return nil }
            return tr("To beat this ghost you need to run \(Int(missing.rounded(.up))) sec/km faster on average.",
                      "For å slå denne ghosten må du løpe \(Int(missing.rounded(.up))) sek/km raskere i snitt.")
        case .incomplete:
            guard let target = report.targetMeters, target > report.meters else { return nil }
            let left = distance(target - report.meters)
            return tr("You had \(left) left.", "Du hadde \(left) igjen.")
        }
    }
}
