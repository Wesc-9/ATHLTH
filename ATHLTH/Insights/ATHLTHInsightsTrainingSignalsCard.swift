import Foundation
import SwiftUI

/// A measured training signal needs a real recorded day, not an inferred
/// value from workout duration, age, or general recovery readiness.
enum ATHLTHInsightsTrainingSignalPolicy {
    static func latest(
        in days: [ATHLTHInsightHealthDay],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ATHLTHInsightHealthDay? {
        let today = calendar.startOfDay(for: now)
        let earliest = calendar.date(
            byAdding: .day, value: -27, to: today
        ) ?? now.addingTimeInterval(-27 * 86_400)

        return days.filter {
            $0.date >= earliest &&
            $0.date <= now &&
            $0.value.isFinite &&
            $0.value > 0
        }
        .max { $0.date < $1.date }
    }
}

/// Real recorded heart-rate time; this is NOT a readiness or performance score.
/// Percentages exclude gaps and readings below 50% of the user's HRmax.
struct ATHLTHInsightZoneDistribution: Equatable {
    let zoneSeconds: [Double]
    let matchedWorkouts: Int
    let maximumHeartRateBPM: Int

    var totalSeconds: Double { zoneSeconds.reduce(0, +) }

    func fraction(for index: Int) -> Double {
        guard zoneSeconds.indices.contains(index), totalSeconds > 0 else {
            return 0
        }
        return zoneSeconds[index] / totalSeconds
    }
}

/// Read-only, deduplicated workout projection, shared by the visible Insights cards.
struct ATHLTHInsightsRecordedSummary: Equatable {
    enum Category: String, CaseIterable, Identifiable {
        case strength, running, walking, sports, other
        var id: String { rawValue }
        var title: String {
            switch self {
            case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
            case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
            case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
            case .sports: return ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
            case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
            }
        }
        var icon: String {
            switch self {
            case .strength: return "dumbbell.fill"
            case .running: return "figure.run"
            case .walking: return "figure.walk"
            case .sports: return "sportscourt.fill"
            case .other: return "figure.mixed.cardio"
            }
        }
        static func classify(_ workout: WorkoutSummary) -> Self {
            if workout.isSports { return .sports }
            switch workout.activity {
            case .strength, .coreTraining: return .strength
            case .running: return .running
            case .walking, .hiking: return .walking
            default: return .other
            }
        }
    }
    struct Entry: Identifiable, Equatable {
        let category: Category
        let seconds: Double
        let sessions: Int
        var id: Category { category }
    }
    var entries: [Entry] = []
    var recentSeconds: Double = 0
    var recentSessions = 0
    var recentActiveDays = 0
    var hasRecordedHistory = false
    var longestRun: WorkoutSummary?
    var longestWorkout: WorkoutSummary?
    var totalSeconds: Double { entries.reduce(0) { $0 + $1.seconds } }
    var weeklyRatio: Double? {
        guard totalSeconds > 0 else { return nil }
        let ratio = recentSeconds / (totalSeconds / 4)
        return ratio.isFinite ? ratio : nil
    }

    static func calculate(_ workouts: [WorkoutSummary], now: Date, calendar: Calendar) -> Self {
        let completed = WorkoutSummary.completedHistory(workouts, from: .distantPast, through: now)
        let today = calendar.startOfDay(for: now)
        let monthStart = calendar.date(byAdding: .day, value: -27, to: today) ?? today
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        var result = Self()
        result.hasRecordedHistory = !completed.isEmpty
        var days = Set<Date>()
        var counts: [Category: Int] = [:]
        var seconds: [Category: Double] = [:]
        for workout in completed {
            if result.longestWorkout.map({ workout.duration > $0.duration }) ?? true {
                result.longestWorkout = workout
            }
            if Category.classify(workout) == .running, let distance = workout.distanceMeters,
               distance.isFinite, distance > 0,
               result.longestRun.map({ distance > ($0.distanceMeters ?? 0) }) ?? true {
                result.longestRun = workout
            }
            guard workout.startDate >= monthStart else { continue }
            let category = Category.classify(workout)
            counts[category, default: 0] += 1
            seconds[category, default: 0] += workout.duration
            if workout.startDate >= weekStart {
                result.recentSeconds += workout.duration
                result.recentSessions += 1
                days.insert(calendar.startOfDay(for: workout.startDate))
            }
        }
        result.recentActiveDays = days.count
        result.entries = Category.allCases.compactMap { category in
            guard let duration = seconds[category], duration > 0 else { return nil }
            return Entry(category: category, seconds: duration, sessions: counts[category, default: 0])
        }
        return result
    }
}

/// Advanced, training-specific Insights. All colors and surfaces are reused
/// from ATHLTHInsightsStyle; no global theme or Overview changes are made.
struct ATHLTHInsightsTrainingSignalsCard: View {
    let reports: [ATHLTHPeriodReport]
    var weekReview: ATHLTHTrainingWeekReview.Snapshot? = nil
    let recordedSummary: ATHLTHInsightsRecordedSummary
    @State private var showMonth = false
    @State private var showingLoadExplanation = false
    @State private var measuredSignalsKey: String?
    @State private var recoverySignalsKey: String?

    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore

    @State private var zones: ATHLTHInsightZoneDistribution?
    @State private var runs: [ATHLTHInsightsRunPerformanceSession] = []
    @State private var cachedRunComparison:
        ATHLTHInsightsRunComparisonPolicy.Comparison?
    @State private var recoveryDays: [ATHLTHInsightHealthDay] = []
    @State private var isLoading = true

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var count: Int { recordedSummary.recentSessions }
    private var restDays: Int { max(0, 7 - recordedSummary.recentActiveDays) }

    private var loadPercent: Double? {
        recordedSummary.weeklyRatio.map { ($0 - 1) * 100 }
    }

    private func percentLabel(_ value: Double) -> String {
        let rounded = Int(abs(value).rounded())
        return (value >= 0 ? "+" : "−") + "\(rounded) %"
    }

    private func durationLabel(_ minutes: Double) -> String {
        let total = max(0, Int(minutes.rounded()))
        let hours = total / 60
        let remainder = total % 60
        return hours > 0
            ? tr("\(hours)h \(remainder)m", "\(hours) t \(remainder) min")
            : "\(remainder) min"
    }

    private var primaryLoadText: String {
        recordedSummary.hasRecordedHistory ? durationLabel(recordedSummary.recentSeconds / 60) : "—"
    }

    private var relativeLoadText: String {
        guard let ratio = recordedSummary.weeklyRatio else { return "—" }
        return ratio.formatted(.number.precision(.fractionLength(2))) + "×"
    }

    private var volumeStatus: String {
        guard let change = loadPercent else { return tr("No comparison yet", "Ingen sammenligning ennå") }
        if change >= 15 { return tr("Above four-week average", "Over fireukerssnittet") }
        if change <= -25 { return tr("Below four-week average", "Under fireukerssnittet") }
        return tr("Near four-week average", "Nær fireukerssnittet")
    }

    private var signalsRefreshKey: String {
        "\(session.profile.userID):\(health.hasRequestedAuthorization):\(health.shouldDeferAutomaticHealthWork):" +
            "\(health.lastSuccessfulRefreshAt?.timeIntervalSince1970 ?? 0):" +
            "\(session.onboardingProfile?.maximumHeartRateBPM ?? 0)"
    }

    private var loadExplanation: String {
        guard recordedSummary.hasRecordedHistory else {
            return tr("No completed workouts are available.", "Ingen fullførte økter er tilgjengelige.")
        }
        guard let change = loadPercent else {
            return tr(
                "A four-week comparison will appear after more recorded workouts.",
                "Sammenligning med fireukerssnittet vises når flere økter er registrert."
            )
        }
        if change >= 50 {
            return tr(
                "Your recorded training time is much higher than your four-week average. Consider your recovery and the distribution of hard sessions.",
                "Registrert treningstid er betydelig over fireukerssnittet. Vurder restitusjon og fordelingen av harde økter."
            )
        }
        if change >= 15 {
            return tr(
                "Training time is above your recent average. Follow the trend across several weeks.",
                "Treningstiden er høyere enn normalt. Følg utviklingen over flere uker."
            )
        }
        if change <= -25 {
            return tr(
                "Training time is below your recent average. This can reflect a lighter week or fewer recorded sessions.",
                "Treningstiden er under snittet. Det kan være en lettere uke eller færre registrerte økter."
            )
        }
        return tr(
            "Recorded weekly training time is close to your four-week average.",
            "Registrert ukentlig treningstid ligger nær fireukerssnittet."
        )
    }

    private var latestRun: ATHLTHInsightsRunPerformanceSession? {
        runs.first {
            $0.averageRunningPowerWatts != nil ||
            $0.averageSpeedKPH != nil
        }
    }

    private var runComparison: ATHLTHInsightsRunComparisonPolicy.Comparison? {
        cachedRunComparison
    }

    private func runDelta(_ isPower: Bool) -> String {
        guard let comparison = runComparison else {
            return tr("No comparable session", "Ingen sammenlignbar økt")
        }
        let current = isPower
            ? comparison.current.averageRunningPowerWatts
            : comparison.current.averageSpeedKPH
        let previous = isPower
            ? comparison.previous.averageRunningPowerWatts
            : comparison.previous.averageSpeedKPH
        guard let current, let previous, previous > 0 else {
            return tr("No comparison", "Ingen sammenligning")
        }
        return percentLabel((current / previous - 1) * 100) +
            tr(" vs similar run", " mot lignende løp")
    }

    private var lastRecovery: ATHLTHInsightHealthDay? {
        ATHLTHInsightsTrainingSignalPolicy.latest(in: recoveryDays)
    }

    private var recoveryDifference: Double? {
        guard let current = lastRecovery else { return nil }
        let start = current.date.addingTimeInterval(-28 * 86_400)
        let previous = recoveryDays.filter {
            $0.date < current.date && $0.date >= start &&
            $0.value.isFinite && $0.value > 0
        }
        guard previous.count >= 3 else { return nil }
        let average = previous.reduce(0.0) { $0 + $1.value } /
            Double(previous.count)
        return current.value - average
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            // Training's first card sits directly over the cover artwork.
            // The old floating "Training signals" title repeated the tab name
            // and visually separated the load card from the image.
            loadCard
            trainingMixCard
            if let report = reports.first(where: { $0.monthly == showMonth }) {
                reportCard(report)
                if !showMonth, let weekReview, weekReview.recordedWorkoutCount > 0 {
                    ATHLTHTrainingWeekTrend(snapshot: weekReview).padding(16).athlthInsightsSurface()
                }
            }
            qualityCard
                .task(id: signalsRefreshKey) { await refreshMeasuredSignals() }
            responseCard
                .task(id: signalsRefreshKey) { await refreshRecoveryMeasurement() }
            coachingCard
        }
        .onChange(of: session.profile.userID) { _, _ in
            zones = nil
            runs = []
            cachedRunComparison = nil
            recoveryDays = []
            measuredSignalsKey = nil
            recoverySignalsKey = nil
        }
    }

    private func reportCard(_ report: ATHLTHPeriodReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(tr("Training report", "Treningsrapport"), icon: "calendar")
            Picker(tr("Period", "Periode"), selection: $showMonth) {
                Text(tr("Last week", "Forrige uke")).tag(false)
                Text(tr("Last month", "Forrige måned")).tag(true)
            }
            .pickerStyle(.segmented)
            Text(report.start.formatted(date: .abbreviated, time: .omitted) + " – " +
                 report.lastDay.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Selected period", "Valgt periode")).font(.caption)
                    Text(durationLabel(report.minutes)).font(.title2.weight(.semibold).monospacedDigit())
                    Text(tr("\(report.sessions) workouts", "\(report.sessions) økter"))
                        .font(.caption)
                    Text(tr("\(report.days) active days", "\(report.days) aktive dager"))
                        .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Previous period", "Perioden før")).font(.caption)
                    Text(report.previousSessions > 0 ? durationLabel(report.previousMinutes) : "—")
                        .font(.title2.weight(.semibold).monospacedDigit())
                    Text(tr("\(report.previousSessions) workouts", "\(report.previousSessions) økter"))
                        .font(.caption)
                    if let start = report.previousStart, let end = report.previousLastDay {
                        Text(start.formatted(date: .abbreviated, time: .omitted) + " – " +
                             end.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if report.sessions == 0 {
                Text(tr("No workouts recorded in the selected period.", "Ingen registrerte økter i valgt periode."))
                    .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            if let delta = report.deltaMinutes {
                Label(delta == 0 ? tr("Same recorded time", "Like mye registrert tid") :
                      tr("\(abs(delta)) min " + (delta > 0 ? "more" : "less"),
                         "\(abs(delta)) min " + (delta > 0 ? "mer" : "mindre")),
                      systemImage: delta == 0 ? "equal" : delta > 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text(tr("No recorded time in the preceding period.", "Ingen registrert treningstid i perioden før."))
                    .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            if report.monthly {
                Text(tr("Calendar months may have different lengths.", "Kalendermåneder kan ha ulik lengde."))
                    .font(.caption2).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
        }
        .foregroundStyle(ATHLTHInsightsStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .athlthInsightsSurface()
    }

    private var loadCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                heading(tr("Load and balance", "Belastning og balanse"), icon: "chart.bar.xaxis")
                Spacer(minLength: 0)
                Button { showingLoadExplanation = true } label: {
                    Image(systemName: "info.circle")
                        .font(.title3)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("How volume is calculated", "Slik beregnes treningsmengden"))
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Training volume · 7 days", "Treningsmengde · 7 dager"))
                        .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
                    Text(primaryLoadText)
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                        .monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                    Text(tr("Recorded time", "Registrert treningstid"))
                        .font(.caption2).foregroundStyle(ATHLTHInsightsStyle.muted)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(relativeLoadText)
                        .font(.title2.weight(.semibold)).monospacedDigit()
                    Text(volumeStatus)
                        .font(.caption.weight(.medium))
                        .multilineTextAlignment(.trailing)
                    if let change = loadPercent {
                        Text(percentLabel(change)).font(.caption2.monospacedDigit())
                    }
                }
            }
            .foregroundStyle(ATHLTHInsightsStyle.ink)
            Divider().overlay(ATHLTHInsightsStyle.track)
            HStack(alignment: .top, spacing: 8) {
                miniMetric(tr("Workouts", "Økter"),
                           value: recordedSummary.hasRecordedHistory ? "\(count)" : "—",
                           detail: tr("Last 7 days", "Siste 7 dager"), symbol: "figure.run")
                miniMetric(tr("Active days", "Aktive dager"),
                           value: recordedSummary.hasRecordedHistory ? "\(recordedSummary.recentActiveDays)" : "—",
                           detail: tr("of 7 days", "av 7 dager"), symbol: "calendar")
                miniMetric(tr("No workout", "Uten økt"),
                           value: recordedSummary.hasRecordedHistory ? "\(restDays)" : "—",
                           detail: tr("of 7 days", "av 7 dager"), symbol: "calendar.badge.minus")
            }
            Text(tr("Intensity is shown separately below.", "Intensitet vises separat lenger ned."))
                .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
        }
        .padding(16)
        .athlthInsightsSurface()
        .alert(tr("Training volume", "Treningsmengde"), isPresented: $showingLoadExplanation) {
            Button(tr("Done", "Ferdig"), role: .cancel) {}
        } message: {
            Text(loadExplanation + "\n\n" + tr(
                "Recorded minutes over the last seven calendar days are compared with the weekly average of the last 28 days (including the current seven). Time does not measure intensity or fatigue. Days without recorded workouts are not necessarily rest days.",
                "Registrerte minutter siste sju kalenderdager sammenlignes med ukesnittet for de siste 28 dagene (inkludert de siste sju). Tid måler ikke intensitet eller utmattelse. Dager uten registrert økt er ikke nødvendigvis hviledager."))
        }
    }

    private var trainingMixCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(tr("Training mix", "Treningsfordeling"), icon: "chart.bar.fill")
            Text(tr("Last 28 days · share of recorded time", "Siste 28 dager · andel registrert tid"))
                .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            if recordedSummary.entries.isEmpty {
                Text(tr("No recorded time in this period.", "Ingen registrert treningstid i perioden."))
                    .font(.subheadline).foregroundStyle(ATHLTHInsightsStyle.muted)
            } else {
                ForEach(recordedSummary.entries) { entry in
                    let fraction = entry.seconds / recordedSummary.totalSeconds
                    VStack(spacing: 5) {
                        HStack {
                            Label(entry.category.title, systemImage: entry.category.icon)
                                .font(.subheadline.weight(.medium))
                            Spacer(minLength: 4)
                            Text(durationLabel(entry.seconds / 60) + " · " +
                                 fraction.formatted(.percent.precision(.fractionLength(0))))
                                .font(.caption.monospacedDigit())
                        }
                        ProgressView(value: fraction)
                            .tint(ATHLTHInsightsStyle.accent)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthInsightsSurface()
    }

    private var qualityCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            heading(tr("Training intensity", "Treningsintensitet"),
                    icon: "bolt.fill")
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Heart-rate zone distribution",
                        "Fordeling i pulssoner"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                Spacer(minLength: 0)
                Text(tr("7 days", "7 dager"))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHInsightsStyle.muted)
            }

            if let zones {
                ForEach(0..<5, id: \.self) { zone in
                    HStack(spacing: 10) {
                        Text("Z\(zone + 1)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHInsightsStyle.ink)
                            .frame(width: 24, alignment: .leading)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(ATHLTHInsightsStyle.track)
                                Capsule()
                                    .fill(ATHLTHInsightsStyle.accent)
                                    .frame(width: max(
                                        0,
                                        geometry.size.width *
                                            zones.fraction(for: zone)
                                    ))
                            }
                        }
                        .frame(height: 9)
                        Text("\(Int((zones.fraction(for: zone) * 100).rounded())) %")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(ATHLTHInsightsStyle.ink)
                            .frame(width: 42, alignment: .trailing)
                    }
                }
                HStack {
                    Text(tr("Time in Z4–Z5", "Tid i Z4–Z5"))
                    Spacer()
                    Text(durationLabel(zones.totalSeconds * (zones.fraction(for: 3) + zones.fraction(for: 4)) / 60))
                        .monospacedDigit()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHInsightsStyle.ink)
                Text(tr(
                    "Recorded heart-rate time across \(zones.matchedWorkouts) workouts. Sensor gaps and readings below Z1 are excluded.",
                    "Målt pulstid fra \(zones.matchedWorkouts) økter. Sensorhull og puls under Z1 er utelatt."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
            } else {
                Label(
                    isLoading
                        ? tr("Reading heart-rate data…", "Henter pulsdata …")
                        : tr(
                            "Zones require a configured maximum heart rate and enough recorded workout heart-rate data.",
                            "Pulssoner krever angitt makspuls og tilstrekkelige pulsmålinger fra treningsøkter."
                        ),
                    systemImage: "heart.text.square"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHInsightsStyle.canvas,
                            in: RoundedRectangle(cornerRadius: 13))
            }

            Divider().overlay(ATHLTHInsightsStyle.track)

            Text(tr("Running measurements", "Løpsmålinger"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHInsightsStyle.ink)
            HStack(spacing: 9) {
                performanceMetric(
                    .runningPower,
                    value: latestRun?.averageRunningPowerWatts,
                    delta: runDelta(true)
                )
                performanceMetric(
                    .runningSpeed,
                    value: latestRun?.averageSpeedKPH,
                    delta: runDelta(false)
                )
            }
            if let latestRun {
                Text(tr(
                    "Both values refer to the run on \(latestRun.endDate.formatted(date: .abbreviated, time: .omitted)). Comparisons only appear for similar sessions.",
                    "Målingene gjelder løpeøkten \(latestRun.endDate.formatted(date: .abbreviated, time: .omitted)). Sammenligning vises bare for lignende økter."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
            }

            NavigationLink {
                ATHLTHInsightsRunningPerformanceView()
            } label: {
                Label(tr("Compare running workouts", "Sammenlign løpeøkter"),
                      systemImage: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .athlthInsightsSurface()
    }

    private var responseCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(tr("Response after training", "Respons etter trening"),
                    icon: "heart.text.square")

            NavigationLink {
                ATHLTHInsightsHealthMetricDetailView(metric: .heartRateRecovery)
            } label: {
                HStack(alignment: .top, spacing: 13) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("Heart-rate recovery", "Pulsfall etter økt"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHInsightsStyle.muted)
                        Text(lastRecovery.map {
                            ATHLTHInsightHealthMetric.heartRateRecovery.formatted(
                                $0.value
                            )
                        } ?? "—")
                            .font(.system(size: 27, weight: .medium,
                                          design: .serif))
                            .foregroundStyle(ATHLTHInsightsStyle.ink)
                            .monospacedDigit()
                        if let delta = recoveryDifference {
                            Text(
                                (delta >= 0 ? "+" : "−") +
                                "\(Int(abs(delta).rounded())) " +
                                tr("beats vs previous 28-day readings",
                                   "slag mot forrige 28-dagers målinger")
                            )
                            .font(.caption2)
                            .foregroundStyle(ATHLTHInsightsStyle.accent)
                        } else {
                            Text(tr("Not enough comparable readings",
                                    "For få sammenlignbare målinger"))
                                .font(.caption2)
                                .foregroundStyle(ATHLTHInsightsStyle.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 6) {
                        Label(tr("Measured response", "Målt respons"),
                              systemImage: "waveform.path.ecg")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHInsightsStyle.accent)
                        Text(tr(
                            "Heart-rate drop after exercise is one observation. Compare similar workouts rather than interpreting a single value as your fitness.",
                            "Pulsfall etter trening er én observasjon. Sammenlign lignende økter fremfor å tolke én måling som kondisjon."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        if lastRecovery?.isEstimated == true {
                            Text(tr("Calculated from real pulse samples",
                                    "Beregnet fra faktiske pulsmålinger"))
                                .font(.caption2)
                                .foregroundStyle(ATHLTHInsightsStyle.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .athlthInsightsSurface()
    }

    private var coachingSignal: ATHLTHUniversalCoachPolicy.TrainingReviewSignal {
        let highFraction = zones.flatMap { distribution -> Double? in
            guard distribution.totalSeconds > 0 else { return nil }
            return distribution.fraction(for: 3) + distribution.fraction(for: 4)
        }
        return ATHLTHUniversalCoachPolicy.trainingReviewSignal(
            volumeChangePercent: loadPercent, highIntensityFraction: highFraction,
            hasRecoveryMeasurement: lastRecovery != nil)
    }

    private var coachingTitle: String {
        switch coachingSignal {
        case .increasedVolume: return tr("A bigger training week", "Mer registrert treningstid")
        case .concentratedIntensity: return tr("A lot of high-intensity time", "Stor andel høy intensitet")
        case .reviewTrend: return tr("See the full pattern", "Se etter helheten")
        case .insufficientEvidence: return tr("Building your training picture", "Bygger opp treningsbildet")
        }
    }

    private var coachingDetail: String {
        switch coachingSignal {
        case .increasedVolume:
            return tr("Recorded duration is well above your recent weekly average. Review intensity and easier days before adding more. Duration alone does not measure fatigue.",
                      "Registrert treningstid ligger godt over ukesnittet. Vurder intensitet og lettere dager før du øker mer. Tid alene måler ikke utmattelse.")
        case .concentratedIntensity:
            return tr("At least a quarter of measured zone time is in Z4–Z5. Review which sessions contributed. This is not an individual intensity limit.",
                      "Minst en fjerdedel av målt sonetid er i Z4–Z5. Se hvilke økter som bidro. Dette er ikke en individuell intensitetsgrense.")
        case .reviewTrend:
            return tr("Review recorded duration, intensity and recovery together over several weeks. A single metric cannot establish progress or readiness.",
                      "Vurder registrert tid, intensitet og restitusjon over flere uker. Én måling alene avgjør ikke progresjon eller treningsklarhet.")
        case .insufficientEvidence:
            return tr("Record workouts and relevant heart-rate data to see more specific patterns. No performance values are estimated.",
                      "Registrer økter og pulsdata for å se tydeligere treningsmønstre. Prestasjonsverdier blir ikke anslått.")
        }
    }

    private var coachingCard: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(ATHLTHInsightsStyle.accent)
                .frame(width: 36, height: 36)
                .background(ATHLTHInsightsStyle.accent.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 7) {
                Text(tr("Training insight", "Treningsinnsikt"))
                    .font(.system(size: 19, weight: .medium, design: .serif))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                Text(coachingTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                Text(coachingDetail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHInsightsStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthInsightsSurface()
    }

    private func heading(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 20, weight: .medium, design: .serif))
            .foregroundStyle(ATHLTHInsightsStyle.ink)
    }

    private func miniMetric(
        _ label: String,
        value: String,
        detail: String,
        symbol: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(ATHLTHInsightsStyle.accent)
            Text(label)
                .font(.caption2)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHInsightsStyle.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func performanceMetric(
        _ metric: ATHLTHInsightHealthMetric,
        value: Double?,
        delta: String
    ) -> some View {
        NavigationLink {
            ATHLTHInsightsHealthMetricDetailView(metric: metric)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(metric.title)
                    .font(.caption)
                    .foregroundStyle(ATHLTHInsightsStyle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(metric.formatted(value))
                    .font(.system(size: 19, weight: .semibold,
                                  design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(delta)
                    .font(.caption2)
                    .foregroundStyle(ATHLTHInsightsStyle.accent)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 87, alignment: .leading)
            .padding(11)
            .background(ATHLTHInsightsStyle.canvas,
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    @MainActor
    private func refreshMeasuredSignals() async {
        let key = signalsRefreshKey
        guard health.hasRequestedAuthorization, health.healthDataAvailable,
              !health.shouldDeferAutomaticHealthWork else {
            zones = nil
            runs = []
            cachedRunComparison = nil
            measuredSignalsKey = nil
            isLoading = false
            return
        }
        guard measuredSignalsKey != key else { return }
        let owner = session.profile.userID
        isLoading = true
        let hrMax = session.onboardingProfile?.maximumHeartRateBPM
        async let zoneQuery = health.insightHeartRateZoneDistribution(maximumHeartRateBPM: hrMax, days: 7)
        async let runningQuery = health.insightRunningPerformanceSessions(days: 90)
        let (distribution, runValues) = await (zoneQuery, runningQuery)
        guard !Task.isCancelled, owner == session.profile.userID,
              key == signalsRefreshKey, health.hasRequestedAuthorization,
              health.healthDataAvailable, !health.shouldDeferAutomaticHealthWork else { return }
        zones = distribution
        let sortedRuns = runValues.sorted { $0.endDate > $1.endDate }
        runs = sortedRuns
        cachedRunComparison = sortedRuns.first(where: {
            $0.averageRunningPowerWatts != nil || $0.averageSpeedKPH != nil
        }).flatMap {
            ATHLTHInsightsRunComparisonPolicy.closestComparable(to: $0, among: sortedRuns)
        }
        measuredSignalsKey = key
        isLoading = false
    }

    @MainActor
    private func refreshRecoveryMeasurement() async {
        let key = signalsRefreshKey
        guard health.hasRequestedAuthorization, health.healthDataAvailable,
              !health.shouldDeferAutomaticHealthWork else {
            recoveryDays = []
            recoverySignalsKey = nil
            return
        }
        guard recoverySignalsKey != key else { return }
        let owner = session.profile.userID
        let values = await health.insightDailyValues(for: .heartRateRecovery, days: 56)
        guard !Task.isCancelled, owner == session.profile.userID,
              key == signalsRefreshKey, health.hasRequestedAuthorization,
              health.healthDataAvailable, !health.shouldDeferAutomaticHealthWork else { return }
        recoveryDays = values
        recoverySignalsKey = key
    }
}

/// Two closed calendar periods. Assign overnight sessions by start date.
/// Both periods use the same completed-workout eligibility and identity rules.
struct ATHLTHPeriodReport {
    let monthly: Bool
    let start: Date
    let lastDay: Date
    let sessions: Int
    let days: Int
    let minutes: Double
    let deltaMinutes: Int?
    var previousMinutes: Double = 0
    var previousSessions: Int = 0
    var previousStart: Date? = nil
    var previousLastDay: Date? = nil

    static func completedPeriods(_ workouts: [WorkoutSummary], now: Date,
                                 calendar: Calendar) -> [Self] {
        var calendar = calendar
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let components: [Calendar.Component] = [.weekOfYear, .month]
        return components.compactMap { unit -> Self? in
            guard let end = calendar.dateInterval(of: unit, for: now)?.start,
                  let start = calendar.date(byAdding: unit, value: -1, to: end),
                  let previous = calendar.date(byAdding: unit, value: -1, to: start),
                  let last = calendar.date(byAdding: .day, value: -1, to: end) else { return nil }
            let completed = WorkoutSummary.completedHistory(workouts, from: previous, through: now)
            var days = Set<Date>()
            var sessions = 0
            var seconds = 0.0
            var prior = 0.0
            var priorSessions = 0
            for workout in completed where workout.startDate < end {
                if workout.startDate < start {
                    prior += workout.duration
                    priorSessions += 1
                } else {
                    days.insert(calendar.startOfDay(for: workout.startDate))
                    sessions += 1
                    seconds += workout.duration
                }
            }
            let minutes = seconds / 60
            let change = minutes.rounded() - (prior / 60).rounded()
            return Self(monthly: unit == .month, start: start, lastDay: last,
                        sessions: sessions, days: days.count, minutes: minutes,
                        deltaMinutes: prior > 0 ? Int(exactly: change) : nil,
                        previousMinutes: prior / 60, previousSessions: priorSessions,
                        previousStart: previous, previousLastDay: calendar.date(byAdding: .day, value: -1, to: start))
        }
    }
}
