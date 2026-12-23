import Charts
import SwiftUI

/// The full story of a finished Ghost Race: who won, by how much and where.
struct ATHLTHGhostRaceReportView: View {
    let report: ATHLTHGhostRaceReport
    /// Off right after a race, while that workout is still being saved.
    var allowsRematch = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let ice = Color(red: 0.36, green: 0.62, blue: 0.86)

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            hero
            comparisonCard
            if report.points.count > 1 { chartCard }
            if report.splits.count > 1 { splitsCard }
            if !report.points.isEmpty { momentsCard }
            analysisCard
            if allowsRematch, let setup = report.setup {
                ATHLTHGhostRematchButton(setup: setup, targetMeters: report.targetMeters,
                                         ghostSeconds: fullGhostSeconds(setup))
            }
            ATHLTHGhostShareButton(result: .init(outcome: report.outcome, gapSeconds: Int(abs(report.gapSeconds).rounded())),
                                   report: report)
        }
        .foregroundStyle(ATHLTHTheme.primaryText)
        .accessibilityIdentifier("athlth-ghost-race-report")
    }

    private var hero: some View {
        ATHLTHGhostRaceHero(title: ATHLTHGhostRaceInsights.headline(report),
                            subtitle: ATHLTHGhostRaceInsights.summary(report), height: 300) {
            if report.outcome != .incomplete, report.outcome != .tied {
                Text(heroGap)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
    }

    private var heroGap: String {
        let gap = time(abs(report.gapSeconds))
        return report.gapSeconds > 0 ? tr("\(gap) ahead", "\(gap) foran") : tr("\(gap) behind", "\(gap) bak")
    }

    /// The complete ghost time, also when the athlete stopped early.
    private func fullGhostSeconds(_ setup: ATHLTHGhostRaceReport.Setup) -> Double {
        guard let meters = setup.targetMeters else { return report.ghostSeconds }
        return meters * setup.paceSeconds / 1_000
    }

    // MARK: You against the ghost

    private var comparisonCard: some View {
        ATHLTHUnifiedCard {
            VStack(spacing: 11) {
                row("", you: tr("You", "Du"), ghost: "Ghost", header: true)
                Divider()
                row(tr("Time", "Tid"), you: time(report.runnerSeconds), ghost: time(report.ghostSeconds),
                    youWins: wins(report.gapSeconds))
                Divider()
                row(tr("Average pace", "Snittfart"), you: pace(report.runnerPace), ghost: pace(report.ghostPace),
                    youWins: wins(report.gapSeconds))
                if let fastest = report.fastestSplit, let ghostBest = report.splits.map(\.ghostPace).min() {
                    Divider()
                    row(tr("Fastest part", "Raskeste del"), you: pace(fastest.runnerPace), ghost: pace(ghostBest),
                        youWins: wins(ghostBest - fastest.runnerPace))
                }
                if report.splits.count > 1 {
                    Divider()
                    row(tr("Parts won", "Delstrekk vunnet"), you: "\(report.splitsWon)", ghost: "\(report.splitsLost)",
                        youWins: report.splitsWon == report.splitsLost ? nil : report.splitsWon > report.splitsLost)
                }
                Divider()
                Text(distanceNote)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var distanceNote: String {
        let compared = tr("Compared over ", "Sammenlignet over ") + ATHLTHGhostRaceInsights.distance(report.meters) + "."
        let lead = Int(abs(report.leadMeters).rounded())
        guard lead >= 1 else { return compared }
        return compared + " " + (report.leadMeters > 0
            ? tr("The ghost was \(lead) m behind when you stopped the race.", "Ghosten var \(lead) m bak da løpet ditt var ferdig.")
            : tr("The ghost was \(lead) m ahead when you stopped the race.", "Ghosten var \(lead) m foran da løpet ditt var ferdig."))
    }

    private func wins(_ difference: Double) -> Bool? { abs(difference) < 0.5 ? nil : difference > 0 }

    private func row(_ title: String, you: String, ghost: String, youWins: Bool? = nil, header: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                Text(you).foregroundStyle(youWins == true ? ATHLTHTrainDesign.bronze : ATHLTHTheme.primaryText)
                    .fontWeight(youWins == true ? .bold : .medium)
                Text(ghost).foregroundStyle(youWins == false ? Self.ice : ATHLTHTheme.primaryText)
                    .fontWeight(youWins == false ? .bold : .medium)
            }
            .font(header ? .caption.weight(.semibold) : .subheadline)
            .monospacedDigit()
            .minimumScaleFactor(0.8)
            .frame(width: dynamicTypeSize.isAccessibilitySize ? 110 : 84, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHidden(header)
    }

    // MARK: Gap through the race

    private var chartCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 10) {
                title(tr("The gap through the race", "Avstanden gjennom løpet"),
                      tr("Above the line you lead. Below it, the ghost leads.", "Over streken leder du. Under leder ghosten."))
                Chart {
                    ForEach(chartPoints) { point in gapMarks(point) }
                    zeroLine
                }
                .chartXAxisLabel("km")
                .chartYAxisLabel(tr("seconds", "sekunder"))
                .frame(height: 170)
                .accessibilityLabel(tr("The gap through the race", "Avstanden gjennom løpet"))
                .accessibilityValue(ATHLTHGhostRaceInsights.summary(report))
            }
        }
    }

    private struct ChartPoint: Identifiable {
        let id: Int
        let kilometers: Double
        let seconds: Double
    }

    private var chartPoints: [ChartPoint] {
        report.points.enumerated().map { index, point in
            ChartPoint(id: index, kilometers: point.meters / 1_000, seconds: point.gapSeconds)
        }
    }

    @ChartContentBuilder
    private func gapMarks(_ point: ChartPoint) -> some ChartContent {
        AreaMark(x: .value("km", point.kilometers), yStart: .value("sec", 0.0), yEnd: .value("sec", point.seconds))
            .foregroundStyle(ATHLTHTrainDesign.bronze.opacity(0.14))
        LineMark(x: .value("km", point.kilometers), y: .value("sec", point.seconds))
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    private var zeroLine: some ChartContent {
        RuleMark(y: .value("sec", 0.0))
            .foregroundStyle(ATHLTHTheme.mutedText.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
    }

    // MARK: Splits

    private var splitsCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 9) {
                title(tr("Part by part", "Del for del"),
                      report.usesMinuteSamples
                        ? tr("Calculated from a measurement every minute.", "Beregnet fra én måling i minuttet.")
                        : tr("Calculated from measurements every few seconds.", "Beregnet fra målinger noen sekunders mellomrom."))
                splitRow(name: "", you: tr("You", "Du"), ghost: "Ghost", difference: tr("Diff", "Diff"), total: tr("Total", "Totalt"), gain: nil, gap: nil, header: true)
                ForEach(report.splits) { split in
                    Divider()
                    splitRow(name: ATHLTHGhostRaceInsights.splitName(split, in: report),
                             you: GhostTargetPaceFormatter.text(secondsPerKilometer: split.runnerPace),
                             ghost: GhostTargetPaceFormatter.text(secondsPerKilometer: split.ghostPace),
                             difference: signed(split.gainSeconds), total: signed(split.gapAfterSeconds),
                             gain: split.gainSeconds, gap: split.gapAfterSeconds, header: false)
                }
                Text(tr("Pace in min/km. Plus means you gained or led, in seconds.",
                        "Fart i min/km. Pluss betyr at du hentet eller ledet, i sekunder."))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }

    private func splitRow(name: String, you: String, ghost: String, difference: String, total: String,
                          gain: Double?, gap: Double?, header: Bool) -> some View {
        HStack(spacing: 4) {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1).minimumScaleFactor(0.7)
            Group {
                Text(you)
                Text(ghost).foregroundStyle(ATHLTHTheme.mutedText)
                Text(difference).fontWeight(.semibold).foregroundStyle(tint(gain))
                Text(total).foregroundStyle(tint(gap))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(width: dynamicTypeSize.isAccessibilitySize ? 62 : 50, alignment: .trailing)
        }
        .font(header ? .caption.weight(.semibold) : .subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("\(name). You \(you), ghost \(ghost), difference \(difference) seconds, total \(total) seconds.",
                               "\(name). Du \(you), ghost \(ghost), forskjell \(difference) sekunder, totalt \(total) sekunder."))
        .accessibilityHidden(header)
    }

    private func tint(_ value: Double?) -> Color {
        guard let value, abs(value) >= 0.5 else { return ATHLTHTheme.primaryText }
        return value > 0 ? ATHLTHTheme.vitality : .orange
    }

    // MARK: Key moments

    private var momentsCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 11) {
                title(tr("Key moments", "Nøkkeløyeblikk"), nil)
                if let lead = report.largestLead {
                    moment("arrow.up.right", tr("Largest lead", "Største ledelse"), at(lead))
                }
                if let deficit = report.largestDeficit {
                    moment("arrow.down.right", tr("Furthest behind", "Lengst bak"), at(deficit))
                }
                moment("arrow.left.arrow.right", tr("Lead changes", "Lederskifter"), "\(report.leadChanges)")
                moment("flag", tr("You led", "Du ledet"),
                       report.shareAhead.formatted(.percent.precision(.fractionLength(0))) + tr(" of the race", " av løpet"))
                if let half = report.halfwayGap {
                    moment("circle.lefthalf.filled", tr("Halfway", "Halvveis"), signed(half) + tr(" sec", " sek"))
                }
                if let fastest = report.fastestSplit {
                    moment("hare", tr("Your fastest part", "Din raskeste del"),
                           ATHLTHGhostRaceInsights.splitName(fastest, in: report) + " · " + pace(fastest.runnerPace))
                }
                if let slowest = report.slowestSplit {
                    moment("tortoise", tr("Your slowest part", "Din tregeste del"),
                           ATHLTHGhostRaceInsights.splitName(slowest, in: report) + " · " + pace(slowest.runnerPace))
                }
            }
        }
    }

    private func at(_ point: ATHLTHGhostRaceReport.Point) -> String {
        "\(Int(abs(point.gapSeconds).rounded())) " + tr("sec at ", "sek etter ") + ATHLTHGhostRaceInsights.distance(point.meters)
    }

    private func moment(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(ATHLTHTrainDesign.bronze).frame(width: 24)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(ATHLTHTheme.mutedText)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    // MARK: Analysis

    @ViewBuilder private var analysisCard: some View {
        let sentences = ATHLTHGhostRaceInsights.sentences(report)
        let next = ATHLTHGhostRaceInsights.nextRace(report)
        if !sentences.isEmpty || next != nil || report.splits.isEmpty {
            ATHLTHUnifiedCard {
                VStack(alignment: .leading, spacing: 11) {
                    title(tr("How you ran", "Slik løp du"), nil)
                    if report.splits.isEmpty {
                        Text(tr("There were too few measurements to compare the race part by part.",
                                "Det var for få målinger til å sammenligne løpet del for del."))
                            .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    ForEach(sentences, id: \.self) { sentence in
                        Text(sentence).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    if let next {
                        if !sentences.isEmpty { Divider() }
                        Label(next, systemImage: "target")
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: Text

    private func title(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func pace(_ seconds: Double) -> String {
        GhostTargetPaceFormatter.text(secondsPerKilometer: seconds) + " /km"
    }

    private func time(_ seconds: Double) -> String {
        let value = max(Int(seconds.rounded()), 0)
        return value >= 3_600 ? String(format: "%d:%02d:%02d", value / 3_600, value / 60 % 60, value % 60)
            : String(format: "%d:%02d", value / 60, value % 60)
    }

    private func signed(_ seconds: Double) -> String {
        let value = Int(seconds.rounded())
        return value > 0 ? "+\(value)" : value < 0 ? "−\(abs(value))" : "0"
    }
}
