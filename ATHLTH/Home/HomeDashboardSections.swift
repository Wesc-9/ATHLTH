import Charts
import SwiftUI

struct HomeGettingStartedPopupView: View {
    @Environment(\.dismiss)
    private var dismiss

    let hasPlan: Bool
    let hasGoal: Bool
    let hasEditedProfile: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(
                    alignment: .leading,
                    spacing: 16
                ) {
                    VStack(
                        alignment: .leading,
                        spacing: 6
                    ) {
                        Text("GETTING STARTED")
                            .font(
                                .caption2
                                    .weight(.bold)
                            )
                            .tracking(2)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .premiumGold
                            )

                        Text(
                            "Make ATHLTH yours"
                        )
                        .font(
                            .system(
                                size: 28,
                                weight: .bold,
                                design: .rounded
                            )
                        )

                        Text(
                            "A few quick steps help ATHLTH tailor training, goals and your profile. You can always change these later."
                        )
                        .font(.subheadline)
                        .foregroundStyle(
                            .secondary
                        )
                        .fixedSize(
                            horizontal: false,
                            vertical: true
                        )
                    }
                    .padding(.bottom, 4)

                    gettingStartedDestination(
                        eyebrow: ATHLTHLocalization.choose(english: "PROFILE", norwegian: "PROFIL"),
                        title: ATHLTHLocalization.choose(english: "Edit your profile", norwegian: "Rediger profilen din"),
                        detail:
                            ATHLTHLocalization.choose(english: "Add your training identity, photo and bio.", norwegian: "Legg til treningsprofil, bilde og bio."),
                        icon:
                            "person.crop.circle.badge.pencil",
                        tint:
                            ATHLTHTheme.accent,
                        complete:
                            hasEditedProfile
                    ) {
                        ATHLTHEditProfileView()
                    }

                    gettingStartedDestination(
                        eyebrow:
                            ATHLTHLocalization.choose(english: "TRAINING PLAN", norwegian: "TRENINGSPLAN"),
                        title:
                            ATHLTHLocalization.choose(english: "Build your training plan", norwegian: "Bygg treningsplanen din"),
                        detail:
                            ATHLTHLocalization.choose(english: "Organize your week and plan workouts ahead.", norwegian: "Sett opp uken og planlegg øktene fremover."),
                        icon:
                            "calendar.badge.clock",
                        tint:
                            ATHLTHTheme.accentDeep,
                        complete:
                            hasPlan
                    ) {
                        AdvancedPlannerView()
                    }

                    gettingStartedDestination(
                        eyebrow: ATHLTHLocalization.choose(english: "GOALS", norwegian: "MÅL"),
                        title:
                            ATHLTHLocalization.choose(english: "Set your first goal", norwegian: "Sett ditt første mål"),
                        detail:
                            ATHLTHLocalization.choose(english: "Set a target and let ATHLTH track your progress.", norwegian: "Sett et mål og la ATHLTH følge fremgangen."),
                        icon: "target",
                        tint: .green,
                        complete: hasGoal
                    ) {
                        GoalCreationView()
                    }

                    Button {
                        dismiss()
                    } label: {
                        Text("Continue to ATHLTH")
                            .font(
                                .headline
                            )
                            .frame(
                                maxWidth:
                                    .infinity
                            )
                    }
                    .buttonStyle(
                        .borderedProminent
                    )
                    .controlSize(.large)
                    .tint(
                        ATHLTHTheme
                            .accentDeep
                    )
                    .padding(.top, 4)
                }
                .padding(20)
                .frame(
                    maxWidth: 620
                )
                .frame(
                    maxWidth: .infinity
                )
            }
            .background(
                ATHLTHPremiumCanvas(
                    accent:
                        ATHLTHTheme
                            .premiumGold
                            .opacity(0.20)
                )
            )
            .navigationTitle(
                "Welcome"
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([
            .medium,
            .large
        ])
        .presentationDragIndicator(
            .visible
        )
    }

    private func gettingStartedDestination<
        Destination: View
    >(
        eyebrow: String,
        title: String,
        detail: String,
        icon: String,
        tint: Color,
        complete: Bool,
        @ViewBuilder destination:
            () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            ATHLTHUnifiedCard {
                HStack(spacing: 14) {
                    Image(
                        systemName: icon
                    )
                    .font(
                        .system(
                            size: 20,
                            weight:
                                .semibold
                        )
                    )
                    .foregroundStyle(tint)
                    .frame(
                        width: 48,
                        height: 48
                    )
                    .background(
                        tint.opacity(0.10),
                        in:
                            RoundedRectangle(
                                cornerRadius:
                                    15,
                                style:
                                    .continuous
                            )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 4
                    ) {
                        Text(eyebrow)
                            .font(
                                .system(
                                    size: 10,
                                    weight:
                                        .bold
                                )
                            ).minimumScaleFactor(0.8)
                            .tracking(1.2)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )

                        Text(title)
                            .font(.headline)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .primaryText
                            )

                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(
                                .secondary
                            )
                            .multilineTextAlignment(
                                .leading
                            )
                    }

                    Spacer()

                    Image(
                        systemName:
                            complete
                                ? "checkmark.circle.fill"
                                : "chevron.right.circle.fill"
                    )
                    .font(
                        .system(
                            size: 21,
                            weight:
                                .semibold
                        )
                    )
                    .foregroundStyle(
                        complete
                            ? ATHLTHTheme
                                .vitality
                            : tint
                    )
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Compact Home dashboard

enum HomeHealthMetricKind:
    String,
    CaseIterable,
    Identifiable {

    case sleep
    case steps
    case respiratoryRate
    case hrv
    case load

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleep:
            return ATHLTHLocalization.choose(english: "Sleep", norwegian: "Søvn")
        case .steps:
            return ATHLTHLocalization.choose(english: "Steps", norwegian: "Skritt")
        case .respiratoryRate:
            return ATHLTHLocalization.choose(english: "Respiration", norwegian: "Respirasjon")
        case .hrv:
            return "HRV"
        case .load:
            return ATHLTHLocalization.choose(english: "Load", norwegian: "Belastning")
        }
    }

    var icon: String {
        switch self {
        case .sleep:
            return "moon.fill"
        case .steps:
            return "figure.walk"
        case .respiratoryRate:
            return "lungs.fill"
        case .hrv:
            return "waveform.path.ecg"
        case .load:
            return "chart.bar.fill"
        }
    }

    var tint: Color {
        // The four Home metrics use vivid, undiluted system accents.
        // Keep the paper cards neutral; full color is reserved for each
        // metric's icon and real measurements, never missing values.
        switch self {
        case .sleep: return .indigo
        case .steps: return .blue
        case .respiratoryRate: return .blue
        case .hrv: return .red
        case .load: return .green
        }
    }

    var unit: String {
        switch self {
        case .sleep:
            return "timer"
        case .steps:
            return "steps"
        case .respiratoryRate:
            return "bpm"
        case .hrv:
            return "ms"
        case .load:
            return "min"
        }
    }
}

struct HomeMetricPoint:
    Identifiable {
    let date: Date
    let value: Double?

    var id: Date { date }
}

/// Training duration has real zero-days. Keep them in the chart and
/// period average, but show the latest day with recorded training separately.
enum HomeTrainingLoadTrend {
    static func latestTrainingDay(in points: [HomeMetricPoint]) -> HomeMetricPoint? {
        points.filter {
            guard let value = $0.value else { return false }
            return value.isFinite && value > 0
        }.max { $0.date < $1.date }
    }
}

/// The step trend uses Apple's cumulative daily quantities, never estimated
/// values. Keep every calendar day in the sequence so the Home mini chart has
/// seven positions; missing HealthKit readings remain nil, not invented zeroes.
enum HomeStepsTrend {
    static func points(
        from samples: [ATHLTHInsightHealthDay],
        days: Int,
        endingAt referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [HomeMetricPoint] {
        let count = min(max(days, 1), 90)
        let today = calendar.startOfDay(for: referenceDate)
        var byDay: [Date: Double] = [:]
        for sample in samples where sample.value.isFinite && sample.value >= 0 {
            byDay[calendar.startOfDay(for: sample.date)] = sample.value
        }
        return (0..<count).compactMap { index in
            guard let date = calendar.date(
                byAdding: .day,
                value: index - count + 1,
                to: today
            ) else { return nil }
            return HomeMetricPoint(date: date, value: byDay[date])
        }
    }
}

private enum HomeHealthMetricRange:
    Int,
    CaseIterable,
    Identifiable {
    case week = 7
    case twoWeeks = 14
    case month = 30
    case quarter = 90

    var id: Int { rawValue }

    var compactTitle: String {
        "\(rawValue)d"
    }

    var title: String {
        ATHLTHLocalization.choose(english: "\(rawValue) DAYS", norwegian: "\(rawValue) DAGER")
    }
}

struct HomeHealthMetricStrip: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var healthSettings: AppSettingsStore
    @EnvironmentObject private var healthSession: AppSessionStore
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @EnvironmentObject private var garminSession: AppSessionStore
    @Environment(\.scenePhase) private var garminScenePhase
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared

    private var garminAccount: UUID? {
        garminScenePhase == .active && garminSession.signedIn && !garminSession.previewModeEnabled
            ? garminSession.profile.userID : nil
    }

    private func garminMetric(_ kind: HomeHealthMetricKind) -> GarminDisplayReading? {
        guard let account = garminAccount, let snapshot = garminStore.snapshot(for: account),
              Calendar.current.isDateInToday(snapshot.measurementDay) else { return nil }
        let apple: Double?
        let garmin: Double?
        let metric: WearableDisplayMetric
        switch kind {
        case .sleep:
            apple = health.sleep.totalAsleep
            garmin = snapshot.sleepSeconds
            metric = .sleep
        case .steps:
            apple = health.training.stepsToday
            garmin = snapshot.steps.map(Double.init)
            metric = .steps
        case .hrv:
            apple = health.heart.hrvMilliseconds
            garmin = snapshot.overnightHRV
            metric = .hrv
        default: return nil
        }
        return WearableDisplaySourcePolicy.garminReading(
            metric: metric, apple: apple, garmin: garmin,
            preference: garminStore.preference(for: account)
        )
    }
    #endif
    @State private var stepHistory: [ATHLTHInsightHealthDay] = []
    @State private var isReadingHealthAgain = false

    let snapshot: RecoveryTrendSnapshot
    let sleepText: String
    let stepsText: String
    let hrvText: String
    let loadText: String
    let readinessText: String?
    /// Off-screen Home must not run HealthKit trend queries during a tab animation.
    var isActive = true

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
            metricLink(
                .sleep,
                value: sleepText
            )

            // Steps now use the same tappable trend card as the other
            // Home measurements. No artificial step target is introduced.
            metricLink(
                .steps,
                value: stepsText
            )

            metricLink(
                .hrv,
                value: hrvText
            )

            metricLink(
                .load,
                value: loadText,
                badge:
                    readinessText
            )
            }
            if healthSession.signedIn && !healthSession.previewModeEnabled && healthSettings.appleHealthIntegrationEnabled && health.healthDataAvailable && health.authorizationStatusChecked && (!health.hasRequestedAuthorization || (health.authorizationReviewNeeded && !health.hasReadableHealthData)) {
                NavigationLink {
                    PersonalHealthProfileView()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.fill").foregroundStyle(Color.pink)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ATHLTHLocalization.choose(english: "Connect Apple Health", norwegian: "Koble til Apple Health")).font(.subheadline.weight(.semibold))
                            Text(ATHLTHLocalization.choose(english: "Review permissions to restore your measurements", norwegian: "Gjennomgå tillatelser for å hente målingene dine")).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }.foregroundStyle(ATHLTHTheme.primaryText).padding(12).frame(maxWidth: .infinity, alignment: .leading).athlthPlanCard()
                }.buttonStyle(.plain)
            } else if healthSession.signedIn && !healthSession.previewModeEnabled && healthSettings.appleHealthIntegrationEnabled && health.hasRequestedAuthorization && (health.isHealthReadingPaused || isReadingHealthAgain) {
                readHealthAgainButton
            }
        }
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        .task(id: "\(isActive)|\(garminAccount?.uuidString ?? "")|\(garminStore.connected)") {
            guard isActive, let account = garminAccount else { return }
            garminStore.refresh(account: account)
        }
        #endif
        // Refresh the real seven-day bars whenever HealthKit publishes fresh
        // data. Previously this one-shot task never reran after the first
        // Health refresh, leaving old/empty bars until a full view reload.
        .task(id: "\(isActive)|\(healthSettings.appleHealthIntegrationEnabled)|\(health.hasRequestedAuthorization)|\(health.lastSuccessfulRefreshAt?.timeIntervalSince1970 ?? 0)|\(health.training.stepsToday ?? -1)") {
            guard isActive, healthSettings.appleHealthIntegrationEnabled, health.hasRequestedAuthorization else { stepHistory = []; return }
            let readings = await health.insightDailyValues(
                for: .steps,
                days: 14
            )
            guard !Task.isCancelled, isActive else { return }
            stepHistory = readings
        }
    }

    /// Reading was paused after repeated interruptions. Empty cards without a
    /// reason look like lost data.
    private var readHealthAgainButton: some View {
        Button {
            guard !isReadingHealthAgain else { return }
            isReadingHealthAgain = true
            Task { @MainActor in
                await health.refreshAfterUserRequest()
                isReadingHealthAgain = false
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.clockwise").foregroundStyle(ATHLTHTheme.primaryText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(english: "Get today's numbers", norwegian: "Hent dagens tall")).font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(english: "Reading from Apple Health was paused. Your data is safe.", norwegian: "Lesing fra Apple Health er satt på pause. Dataene dine er trygge.")).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                }
                Spacer()
                if isReadingHealthAgain { ProgressView() }
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .athlthPlanCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-home-read-health-again")
    }

    private func metricLink(
        _ kind: HomeHealthMetricKind,
        value: String,
        badge: String? = nil
    ) -> some View {
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        let reading = garminMetric(kind)
        #else
        let reading: GarminDisplayReading? = nil
        #endif
        return NavigationLink {
            #if ATHLTH_GARMIN_PERSONAL && DEBUG
            HomeHealthMetricDetailView(kind: kind, snapshot: snapshot)
            #else
            HomeHealthMetricDetailView(kind: kind, snapshot: snapshot)
            #endif
        } label: {
            VStack(
                alignment: .leading,
                spacing: 6
            ) {
                HStack(spacing: 4) {
                    Image(
                        systemName: kind.icon
                    )
                    .font(
                        .system(
                            size: 11.5,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        kind.tint
                    )

                    Text(kind.title)
                        .font(
                            .system(
                                size:
                                    kind ==
                                        .respiratoryRate ||
                                    kind ==
                                        .load
                                        ? 8.6
                                        : 10,
                                weight: .semibold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .primaryText
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Spacer(
                        minLength: 0
                    )

                    Image(
                        systemName:
                            "chevron.right"
                    )
                    .font(
                        .system(
                            size: 8,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                            .opacity(0.72)
                    )
                }

                Text(reading?.formattedValue ?? value)
                    .font(
                        .system(
                            size: 17,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(
                        0.62
                    )

                HStack(spacing: 4) {
                    if let reading {
                        Text(reading.sourceLabel)
                            .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
                            .lineLimit(1)
                    } else if let change =
                            changePercent(
                                for: kind
                            ) {
                        Image(
                            systemName:
                                change >= 0
                                    ? "arrow.up"
                                    : "arrow.down"
                        )
                        .font(
                            .system(
                                size: 8,
                                weight: .bold
                            )
                        )

                        Text(
                            changeText(
                                change
                            )
                        )
                        .font(
                            .system(
                                size: 10,
                                weight: .semibold
                            )
                        ).minimumScaleFactor(0.8)
                    } else if let badge {
                        Text(badge)
                            .font(
                                .system(
                                    size: 10,
                                    weight:
                                        .semibold
                                )
                            ).minimumScaleFactor(0.8)
                            .lineLimit(1)
                    } else {
                        Text(ATHLTHLocalization.choose(english: "7 days", norwegian: "7 dager"))
                            .font(
                                .system(
                                    size: 10,
                                    weight:
                                        .medium
                                )
                            ).minimumScaleFactor(0.8)
                    }
                }
                .foregroundStyle(
                    reading != nil ? ATHLTHTheme.mutedText : changeTint(for: kind)
                )
                .frame(height: 13)

                HomeMetricMiniBars(
                    values:
                        reading != nil
                            ? garminBarValues(kind)
                            : Array(points(for: kind).suffix(7).map(\.value)),
                    tint: kind.tint,
                    zeroIsEmpty:
                        kind == .load
                )
                .frame(height: 24)
            }
            .padding(
                .horizontal,
                9
            )
            .padding(
                .vertical,
                10
            )
            .frame(
                maxWidth: .infinity,
                alignment: .leading
            )
            .background(
                ATHLTHTrainDesign.paper,
                in: RoundedRectangle(
                    cornerRadius: 17,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 17,
                    style: .continuous
                )
                .stroke(
                    Color.primary.opacity(0.055),
                    lineWidth: 0.7
                )
            }
        }
        .buttonStyle(.plain)
    }

    private func garminBarValues(_ kind: HomeHealthMetricKind) -> [Double?] {
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        if let account = garminAccount, let metric = kind.garminLibraryMetric {
            let series = garminStore.libraryHistory(metric, account: account, days: 7)
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: .now)
            return (0..<7).reversed().map { offset in
                guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
                return series.first { calendar.isDate($0.date, inSameDayAs: date) }?.value
            }
        }
        #endif
        return Array(repeating: nil, count: 7)
    }

    private func points(
        for kind: HomeHealthMetricKind
    ) -> [HomeMetricPoint] {
        if kind == .steps {
            return HomeStepsTrend.points(from: stepHistory, days: 14)
        }

        return snapshot.days.map { day in
            let value: Double?

            switch kind {
            case .sleep:
                value =
                    day.sleepDuration.map {
                        $0 / 3_600
                    }
            case .steps:
                // Handled by HealthKit's daily cumulative step history above.
                value = nil
            case .respiratoryRate:
                value =
                    day.respiratoryRate
            case .hrv:
                value =
                    day.hrvMilliseconds
            case .load:
                value =
                    day.trainingMinutes
            }

            return HomeMetricPoint(
                date: day.date,
                value: value
            )
        }
    }

    private func changePercent(
        for kind: HomeHealthMetricKind
    ) -> Double? {
        let values =
            points(for: kind)
                .suffix(14)
                .map(\.value)

        guard values.count >= 8 else {
            return nil
        }

        let recent =
            Array(
                values.suffix(7)
            )
            .compactMap { $0 }
        let previous =
            Array(
                values.dropLast(
                    min(7, values.count)
                )
                .suffix(7)
            )
            .compactMap { $0 }

        guard !recent.isEmpty,
              !previous.isEmpty
        else {
            return nil
        }

        let currentAverage =
            recent.reduce(0, +) /
            Double(recent.count)
        let previousAverage =
            previous.reduce(0, +) /
            Double(previous.count)

        guard previousAverage > 0 else {
            return nil
        }

        return
            ((currentAverage -
                previousAverage) /
                previousAverage) *
            100
    }

    private func changeTint(
        for kind: HomeHealthMetricKind
    ) -> Color {
        guard let change =
                changePercent(
                    for: kind
                )
        else {
            return ATHLTHTheme
                .mutedText
        }

        switch kind {
        case .respiratoryRate:
            return ATHLTHTheme.accentDeep
        case .steps:
            // Step counts describe activity, not a good/bad recovery score.
            return .blue
        case .load:
            return ATHLTHTheme
                .accentDeep
        case .sleep, .hrv:
            return change >= 0
                ? ATHLTHTheme.vitality
                : .orange
        }
    }

    private func changeText(
        _ value: Double
    ) -> String {
        let prefix =
            value > 0 ? "+" : ""
        return
            "\(prefix)\(Int(value.rounded())) %"
    }
}

/// Stateless calculations used by Home's tiny recovery charts. SwiftUI may
/// render chart layout on AsyncRenderer, so these helpers must not inherit
/// View / MainActor isolation or access an observable store.
enum HomeMetricMiniBarMath {
    nonisolated static func roundedScaleMaximum(_ value: Double) -> Double {
        guard value > 0 else { return 1 }

        let magnitude = pow(10, floor(log10(value)))
        let normalized = value / magnitude
        let rounded: Double
        switch normalized {
        case ...1: rounded = 1
        case ...2: rounded = 2
        case ...4: rounded = 4
        case ...5: rounded = 5
        default: rounded = 10
        }
        return max(rounded * magnitude, value)
    }

    nonisolated static func barHeight(
        value: Double?,
        maximum: Double,
        availableHeight: CGFloat,
        zeroIsEmpty: Bool
    ) -> CGFloat {
        guard let value, value.isFinite, value >= 0 else { return 4 }
        if zeroIsEmpty && value <= 0 { return 0 }
        return max(4, availableHeight * CGFloat(min(value / maximum, 1)))
    }
}

private struct HomeMetricMiniBars: View {
    let values: [Double?]
    let tint: Color
    let zeroIsEmpty: Bool

    var body: some View {
        // Snapshot everything before entering SwiftUI's asynchronous geometry
        // renderer. This closure must not call MainActor-isolated view methods.
        let resolved: [Double?] = values.isEmpty
            ? Array(repeating: nil, count: 7)
            : values
        let valid = resolved.compactMap { $0 }.filter { $0.isFinite && $0 >= 0 }
        let rawMaximum = valid.max() ?? 0
        let maximum = zeroIsEmpty
            ? HomeMetricMiniBarMath.roundedScaleMaximum(rawMaximum)
            : max(rawMaximum, 0.001)
        let color = tint
        let treatsZeroAsEmpty = zeroIsEmpty

        return GeometryReader { @Sendable proxy in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(resolved.enumerated()), id: \.offset) { _, value in
                    Capsule()
                        .fill(
                            value == nil
                                ? color.opacity(0.10)
                                : color
                        )
                        .frame(maxWidth: .infinity)
                        .frame(
                            height: HomeMetricMiniBarMath.barHeight(
                                value: value,
                                maximum: maximum,
                                availableHeight: proxy.size.height,
                                zeroIsEmpty: treatsZeroAsEmpty
                            )
                        )
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct HomeHealthMetricDetailView:
    View {
    @EnvironmentObject private var health:
        HealthKitManager
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @EnvironmentObject private var garminSession: AppSessionStore
    @Environment(\.scenePhase) private var garminPhase
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    private var garminAccount: UUID? {
        garminPhase == .active && garminSession.signedIn && !garminSession.previewModeEnabled
            ? garminSession.profile.userID : nil
    }
    #endif

    let kind: HomeHealthMetricKind
    let snapshot:
        RecoveryTrendSnapshot

    @State private var selectedRange:
        HomeHealthMetricRange = .week
    @State private var loadedSnapshot:
        RecoveryTrendSnapshot?
    @State private var loadedSteps: [ATHLTHInsightHealthDay] = []
    @State private var isLoadingRange = false

    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: 18
            ) {
                HStack(spacing: 12) {
                    Image(
                        systemName:
                            kind.icon
                    )
                    .font(
                        .system(
                            size: 20,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        kind.tint
                    )
                    .frame(
                        width: 48,
                        height: 48
                    )
                    .background(
                        kind.tint.opacity(
                            0.10
                        ),
                        in:
                            RoundedRectangle(
                                cornerRadius: 15,
                                style:
                                    .continuous
                            )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(kind.title)
                            .font(
                                .title2
                                    .weight(
                                        .bold
                                    )
                            )

                        Text(garminReading.map { $0.source + ATHLTHLocalization.choose(english: " · available history", norwegian: " · tilgjengelig historikk") } ?? detailSubtitle)
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }

                    Spacer()
                }

                ATHLTHUnifiedCard {
                    HStack(
                        alignment: .top
                    ) {
                        VStack(
                            alignment:
                                .leading,
                            spacing: 3
                        ) {
                            Text(kind == .load
                                 ? ATHLTHLocalization.choose(english: "Latest training day", norwegian: "Siste treningsdag")
                                 : ATHLTHLocalization.choose(english: "Latest value", norwegian: "Siste verdi"))
                                .font(
                                    .caption
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )

                            Text(latestValueText)
                                .font(
                                    .system(
                                        size: 28,
                                        weight: .bold,
                                        design:
                                            .rounded
                                    )
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                            if kind == .load {
                                if let latest = latestTrainingDay {
                                    Text(latest.date.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHTheme.mutedText)
                                } else {
                                    Text(ATHLTHLocalization.choose(
                                        english: "No training in this period",
                                        norwegian: "Ingen trening i perioden"
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                                }
                            }
                        }

                        Spacer(minLength: 16)

                        VStack(
                            alignment: .trailing,
                            spacing: 3
                        ) {
                            Text(selectedRange.title)
                                .font(
                                    .system(
                                        size: 10,
                                        weight: .bold
                                    )
                                ).minimumScaleFactor(0.8)
                                .tracking(1.1)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .accentDeep
                                )

                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Average",
                                    norwegian: "Gjennomsnitt"
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )

                            Text(averageValueText)
                                .font(
                                    .system(
                                        size: 20,
                                        weight: .semibold,
                                        design:
                                            .rounded
                                    )
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                        }
                    }

                    Picker(
                        ATHLTHLocalization.choose(english: "Period", norwegian: "Periode"),
                        selection:
                            $selectedRange
                    ) {
                        ForEach(
                            HomeHealthMetricRange
                                .allCases
                        ) { range in
                            Text(
                                range.compactTitle
                            )
                            .tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 12)

                    if isLoadingRange {
                        ProgressView(
                            ATHLTHLocalization.choose(english: "Loading \(selectedRange.rawValue) days…", norwegian: "Henter \(selectedRange.rawValue) dager…")
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                        .frame(
                            maxWidth:
                                .infinity
                        )
                        .padding(.top, 6)
                    }

                    if kind == .steps &&
                        !isLoadingRange &&
                        points.allSatisfy({ $0.value == nil }) {
                        ContentUnavailableView(
                            ATHLTHLocalization.choose(
                                english: "No steps recorded",
                                norwegian: "Ingen registrerte skritt"
                            ),
                            systemImage: "figure.walk",
                            description: Text(ATHLTHLocalization.choose(
                                english: "Apple Health has no readable step data for this period.",
                                norwegian: "Apple Health har ingen lesbare skrittdata i denne perioden."
                            ))
                        )
                        .frame(height: 210)
                    } else {
                        detailChart
                            .frame(height: 210)
                            .padding(.top, 10)
                    }
                }

                ATHLTHUnifiedCard {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "About the data",
                            norwegian: "Om dataene"
                        )
                    )
                    .font(
                        .headline
                            .weight(
                                .bold
                            )
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 14
                    ) {
                        metricInfoRow(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "What it is",
                                    norwegian: "Hva det er"
                                ),
                            icon: "info.circle",
                            text: whatItIs
                        )

                        Divider()
                            .opacity(0.55)

                        metricInfoRow(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "How it is measured",
                                    norwegian: "Hvordan det måles"
                                ),
                            icon: "applewatch",
                            text: howItIsMeasured
                        )

                        Divider()
                            .opacity(0.55)

                        metricInfoRow(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "How to use it in training",
                                    norwegian: "Hvordan bruke det i trening"
                                ),
                            icon: "figure.run",
                            text: trainingUse
                        )
                    }
                    .padding(.top, 8)
                }
            }
            .padding(16)
        }
        .background(
            ATHLTHTheme.canvasTop
                .ignoresSafeArea()
        )
        .navigationTitle(
            kind.title
        )
        .navigationBarTitleDisplayMode(
            .inline
        )
        .task(id: selectedRange) {
            await loadSelectedRange()
        }
    }

    @ViewBuilder
    private var detailChart:
        some View {
        let data = points

        Chart(data) { point in
            if let value =
                    point.value {
                if kind == .load {
                    BarMark(
                        x: .value(
                            ATHLTHLocalization.choose(english: "Day", norwegian: "Dag"),
                            point.date
                        ),
                        y: .value(
                            ATHLTHLocalization.choose(english: "Value", norwegian: "Verdi"),
                            value
                        )
                    )
                    .foregroundStyle(
                        kind.tint
                    )
                    .cornerRadius(4)
                } else {
                    LineMark(
                        x: .value(
                            ATHLTHLocalization.choose(english: "Day", norwegian: "Dag"),
                            point.date
                        ),
                        y: .value(
                            ATHLTHLocalization.choose(english: "Value", norwegian: "Verdi"),
                            value
                        )
                    )
                    .foregroundStyle(
                        kind.tint
                    )
                    .lineStyle(
                        StrokeStyle(
                            lineWidth: 2.2,
                            lineCap: .round,
                            lineJoin:
                                .round
                        )
                    )
                    .interpolationMethod(
                        .catmullRom
                    )

                    PointMark(
                        x: .value(
                            ATHLTHLocalization.choose(english: "Day", norwegian: "Dag"),
                            point.date
                        ),
                        y: .value(
                            ATHLTHLocalization.choose(english: "Value", norwegian: "Verdi"),
                            value
                        )
                    )
                    .foregroundStyle(
                        kind.tint
                    )
                }
            }
        }
        .chartXAxis {
            AxisMarks(
                values:
                    .automatic(
                        desiredCount: 5
                    )
            ) {
                AxisValueLabel(
                    format:
                        .dateTime
                            .day()
                )
            }
        }
        .chartYAxis {
            AxisMarks(
                position: .leading
            )
        }
    }

    private var activeSnapshot:
        RecoveryTrendSnapshot {
        if let loadedSnapshot,
           loadedSnapshot.days.count >=
            selectedRange.rawValue {
            return loadedSnapshot
        }

        return snapshot
    }

    private var garminReading: GarminLibraryReading? {
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        if let account = garminAccount, let metric = kind.garminLibraryMetric {
            return garminStore.libraryReading(metric, account: account, apple: metric.currentValue(in: health))
        }
        #endif
        return nil
    }

    private var points:
        [HomeMetricPoint] {
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        if garminReading != nil, let account = garminAccount, let metric = kind.garminLibraryMetric {
            return garminStore.libraryHistory(metric, account: account, days: selectedRange.rawValue)
                .map { HomeMetricPoint(date: $0.date, value: $0.value) }
        }
        #endif
        if kind == .steps {
            return HomeStepsTrend.points(
                from: loadedSteps,
                days: selectedRange.rawValue
            )
        }
        return activeSnapshot.days
            .suffix(selectedRange.rawValue)
            .map { day in
                let value: Double?

                switch kind {
                case .sleep:
                    value =
                        day.sleepDuration.map {
                            $0 / 3_600
                        }
                case .steps:
                    // Step history is fetched separately from Apple Health.
                    value = nil
                case .respiratoryRate:
                    value =
                        day.restingHeartRate
                case .hrv:
                    value =
                        day.hrvMilliseconds
                case .load:
                    value =
                        day.trainingMinutes
                }

                return HomeMetricPoint(
                    date: day.date,
                    value: value
                )
            }
    }

    @MainActor
    private func loadSelectedRange()
        async {
        let requestedDays =
            selectedRange.rawValue

        if kind == .steps {
            isLoadingRange = true
            let readings = await health.insightDailyValues(
                for: .steps,
                days: requestedDays
            )
            guard !Task.isCancelled else { return }
            loadedSteps = readings
            isLoadingRange = false
            return
        }

        if requestedDays <=
            snapshot.days.count {
            isLoadingRange = false
            return
        }

        if let loadedSnapshot,
           loadedSnapshot.days.count >=
            requestedDays {
            isLoadingRange = false
            return
        }

        isLoadingRange = true

        let fetched =
            await health
                .recoveryTrendSnapshot(
                    days: requestedDays
                )

        guard !Task.isCancelled else {
            return
        }

        loadedSnapshot = fetched
        isLoadingRange = false
    }

    private var latestTrainingDay: HomeMetricPoint? {
        HomeTrainingLoadTrend.latestTrainingDay(in: points)
    }

    private var latestValueText:
        String {
        if kind == .load {
            guard let value = latestTrainingDay?.value else { return "—" }
            return formattedMetricValue(value)
        }
        if let reading = garminReading { return formattedMetricValue(reading.value) }
        // Match the live Home sleep value, not a possibly older trend cache.
        if kind == .sleep, health.sleep.totalAsleep > 0 {
            return formattedMetricValue(health.sleep.totalAsleep / 3_600)
        }
        if kind == .steps, let today = health.training.stepsToday,
            today.isFinite, today >= 0 {
            return formattedMetricValue(today)
        }

        guard let value =
                points
                    .reversed()
                    .compactMap(
                        \.value
                    )
                    .first
        else {
            return "—"
        }

        return formattedMetricValue(value)
    }

    private var averageValueText:
        String {
        let values =
            points
                .compactMap(\.value)
                .filter {
                    $0.isFinite &&
                        $0 >= 0
                }

        guard !values.isEmpty else {
            return "—"
        }

        let average =
            values.reduce(0, +) /
                Double(values.count)

        return formattedMetricValue(
            average
        )
    }

    private func formattedMetricValue(
        _ value: Double
    ) -> String {
        switch kind {
        case .sleep:
            let totalMinutes =
                Int(
                    (value * 60)
                        .rounded(.down)
                )
            return
                "\(totalMinutes / 60) \(ATHLTHMetricText.hourUnit) \(totalMinutes % 60) min"
        case .steps:
            return Int(value.rounded()).formatted()
        case .respiratoryRate:
            return
                "\(Int(value.rounded())) bpm"
        case .hrv:
            return
                "\(Int(value.rounded())) ms"
        case .load:
            return
                "\(Int(value.rounded())) min"
        }
    }

    private var detailSubtitle:
        String {
        switch kind {
        case .sleep:
            return ATHLTHLocalization.choose(
                english: "Recorded sleep from Apple Health.",
                norwegian: "Registrert søvn fra Apple Health."
            )
        case .steps:
            return ATHLTHLocalization.choose(
                english: "Recorded steps from Apple Health.",
                norwegian: "Registrerte skritt fra Apple Health."
            )
        case .respiratoryRate:
            return
                "Daglig respirasjonsfrekvens fra Apple Health."
        case .hrv:
            return
                "Daglig HRV fra Apple Health."
        case .load:
            return
                "Treningsminutter per dag."
        }
    }

    private func metricInfoRow(
        title: String,
        icon: String,
        text: String
    ) -> some View {
        HStack(
            alignment: .top,
            spacing: 10
        ) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 14,
                        weight: .semibold
                    )
                )
                .foregroundStyle(kind.tint)
                .frame(
                    width: 30,
                    height: 30
                )
                .background(
                    kind.tint.opacity(0.09),
                    in: RoundedRectangle(
                        cornerRadius: 9,
                        style: .continuous
                    )
                )

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(title)
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )

                Text(text)
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }
        }
    }

    private var whatItIs: String {
        switch kind {
        case .sleep:
            return ATHLTHLocalization.choose(
                english:
                    "Sleep duration is the amount of sleep recorded for the night. It is most useful as a trend together with how rested you feel.",
                norwegian:
                    "Søvn viser hvor mye søvn som er registrert gjennom natten. Det er mest nyttig som en trend sammen med hvordan du faktisk føler deg."
            )
        case .steps:
            return ATHLTHLocalization.choose(
                english: "Steps show the total number of steps recorded during a day. There is no automatic step goal.",
                norwegian: "Skritt viser det totale antallet registrerte skritt i løpet av dagen. Det settes ikke noe automatisk skrittmål."
            )
        case .respiratoryRate:
            return ATHLTHLocalization.choose(
                english:
                    "Respiratory rate is the number of breaths you take per minute. Your personal baseline and longer-term trend are more useful than comparison with other people.",
                norwegian:
                    "Respirasjonsfrekvens er antall pust du tar per minutt. Din egen grunnlinje og utviklingen over tid er mer nyttig enn å sammenligne tallet med andre."
            )
        case .hrv:
            return ATHLTHLocalization.choose(
                english:
                    "HRV is the variation in time between consecutive heartbeats. It reflects autonomic nervous-system activity and naturally varies from day to day.",
                norwegian:
                    "HRV er variasjonen i tid mellom påfølgende hjerteslag. Den gjenspeiler aktivitet i det autonome nervesystemet og varierer naturlig fra dag til dag."
            )
        case .load:
            return ATHLTHLocalization.choose(
                english:
                    "Training load summarizes how much recorded training you have accumulated. This view currently uses training duration as its main input.",
                norwegian:
                    "Belastning oppsummerer hvor mye registrert trening du har samlet. Denne visningen bruker foreløpig treningsvarighet som hovedgrunnlag."
            )
        }
    }

    private var howItIsMeasured: String {
        switch kind {
        case .sleep:
            return ATHLTHLocalization.choose(
                english:
                    "ATHLTH reads compatible sleep records from Apple Health. Apple Watch and other supported sources can contribute these records. Missing nights are left empty rather than estimated.",
                norwegian:
                    "ATHLTH leser kompatible søvnregistreringer fra Apple Health. Apple Watch og andre støttede kilder kan bidra med data. Netter uten data blir stående tomme i stedet for å bli estimert."
            )
        case .steps:
            return ATHLTHLocalization.choose(
                english: "ATHLTH reads daily cumulative step counts from Apple Health, including supported iPhone and Apple Watch sources. Days without readings remain empty, not estimated.",
                norwegian: "ATHLTH leser daglige skrittellinger fra Apple Health, blant annet fra iPhone og Apple Watch. Dager uten målinger blir stående tomme, ikke estimert."
            )
        case .respiratoryRate:
            return ATHLTHLocalization.choose(
                english:
                    "ATHLTH reads respiratory-rate samples from Apple Health. Compatible Apple Watch models can estimate breathing rate during suitable periods, especially during sleep.",
                norwegian:
                    "ATHLTH leser respirasjonsfrekvens fra Apple Health. Kompatible Apple Watch-modeller kan estimere pustefrekvens i egnede perioder, særlig under søvn."
            )
        case .hrv:
            return ATHLTHLocalization.choose(
                english:
                    "ATHLTH reads HRV samples from Apple Health, reported in milliseconds. Apple Watch can record HRV during suitable periods, including when you are still or during supported sessions.",
                norwegian:
                    "ATHLTH leser HRV-målinger fra Apple Health, oppgitt i millisekunder. Apple Watch kan registrere HRV i egnede perioder, blant annet når du er i ro eller under støttede målinger."
            )
        case .load:
            return ATHLTHLocalization.choose(
                english:
                    "ATHLTH uses recorded workouts and their duration. A minute of easy walking and a minute of hard intervals are therefore not treated as physiologically identical; the graph is a duration-based overview.",
                norwegian:
                    "ATHLTH bruker registrerte treningsøkter og varigheten deres. Ett minutt rolig gange og ett minutt harde intervaller regnes derfor ikke som fysiologisk identiske; grafen er en varighetsbasert oversikt."
            )
        }
    }

    private var trainingUse: String {
        switch kind {
        case .sleep:
            return ATHLTHLocalization.choose(
                english:
                    "Use several nights together with energy, soreness and your planned session. Repeatedly short sleep can be a reason to reduce volume or intensity, while one short night does not automatically require a change.",
                norwegian:
                    "Se flere netter i sammenheng med energi, muskelømhet og den planlagte økten. Gjentatt kort søvn kan være et signal om å redusere volum eller intensitet, mens én kort natt ikke automatisk betyr at planen må endres."
            )
        case .steps:
            return ATHLTHLocalization.choose(
                english: "Compare daily movement with recent training and recovery. The trend describes activity, not whether you met a target or need harder exercise.",
                norwegian: "Se skrittene i sammenheng med daglig aktivitet, trening og restitusjon. Trenden viser bevegelse, ikke om du har nådd et mål eller bør trene hardere."
            )
        case .respiratoryRate:
            return ATHLTHLocalization.choose(
                english:
                    "Compare the trend with your own recent baseline. A persistent change together with poor sleep, fatigue or feeling unwell can be a reason to keep training flexible. Do not use one respiratory-rate reading alone to set training intensity.",
                norwegian:
                    "Sammenlign utviklingen med din egen nyere grunnlinje. En vedvarende endring sammen med dårlig søvn, tretthet eller sykdomsfølelse kan være en grunn til å holde treningen fleksibel. Ikke bruk én respirasjonsmåling alene til å styre intensiteten."
            )
        case .hrv:
            return ATHLTHLocalization.choose(
                english:
                    "Look for a multi-day pattern relative to your own baseline. A sustained drop together with other recovery signals can support reducing intensity or volume. A single low HRV value is common and is not a diagnosis.",
                norwegian:
                    "Se etter utviklingen over flere dager mot din egen grunnlinje. Et vedvarende fall sammen med andre restitusjonssignaler kan støtte lavere intensitet eller volum. En enkelt lav HRV-måling er vanlig og er ikke en diagnose."
            )
        case .load:
            return ATHLTHLocalization.choose(
                english:
                    "Use the trend to see whether recent training volume is rising, stable or falling. Combine it with workout intensity, soreness and recovery before changing your plan.",
                norwegian:
                    "Bruk utviklingen til å se om treningsmengden nylig øker, er stabil eller faller. Se den sammen med intensitet, muskelømhet og restitusjon før du endrer planen."
            )
        }
    }
}

/// One source of truth for today's small Home calendar card.
/// Standalone sessions created from Weekly Progress live outside the active
/// training plan, so both sources must be merged before limiting visible rows.
enum HomeTodayCalendarSchedule {
    // Today plus the next fourteen calendar dates, including the last day.
    static func upcomingDays(referenceDate: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: referenceDate)
        return (0...14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    static func upcomingInterval(referenceDate: Date = Date(), calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: referenceDate)
        let end = calendar.date(byAdding: .day, value: 15, to: today) ?? today.addingTimeInterval(15 * 86_400)
        return DateInterval(start: today, end: end)
    }

    static func workouts(
        plan: TrainingPlan?,
        standalone: [PlannedSession],
        on date: Date = Date(),
        calendar: Calendar = .current
    ) -> [PlannedSession] {
        let planned = plan.map {
            ATHLTHTrainingPlanSchedule.sessions(
                in: $0, on: date, calendar: calendar
            )
        } ?? []

        let independent = standalone.filter { workout in
            guard let start = workout.scheduledStart else { return false }
            return calendar.isDate(start, inSameDayAs: date)
        }

        // A standalone revision takes priority over an older plan copy with
        // the same stable ID. Never show duplicate calendar entries.
        let independentIDs = Set(independent.map(\.id))
        let combined = planned.filter { !independentIDs.contains($0.id) } +
            independent

        return combined.sorted { lhs, rhs in
            let first = lhs.scheduledStart ?? .distantFuture
            let second = rhs.scheduledStart ?? .distantFuture
            return first == second
                ? lhs.id.uuidString < rhs.id.uuidString
                : first < second
        }
    }
}

/// Pure calendar calculations shared by Home's week pager and tests.
/// Plan weeks start on the configured plan start, not necessarily Monday.
enum HomeWeeklyProgressCalendar {
    /// HealthKit maps ball sports and play to .other. Preserve their sports
    /// identity in the weekly summary without relabeling generic workouts.
    static func extraWorkoutIcon(activity: WorkoutActivity?, sportsOnly: Bool) -> String {
        if sportsOnly { return "sportscourt.fill" }
        return activity?.icon ?? "figure.mixed.cardio"
    }

    /// Only use a plan ID when this exact workout belongs to that plan.
    /// Standalone calendar workouts intentionally have no plan parent.
    static func containingPlanID(
        for workout: PlannedSession,
        in plan: TrainingPlan?
    ) -> UUID? {
        guard let plan else { return nil }
        let containsWorkout = plan.weeks.contains { week in
            week.days.contains { day in
                day.sessions.contains { $0.id == workout.id }
            }
        }
        return containsWorkout ? plan.id : nil
    }

    // The Home shortcut must never offer scheduling on a previous day.
    // Compare calendar days rather than clock times, so today is allowed all day.
    static func canScheduleStandalone(
        on date: Date,
        asOf now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        calendar.startOfDay(for: date) >=
            calendar.startOfDay(for: now)
    }

    static func weekInterval(
        offset: Int,
        referenceDate: Date,
        calendar: Calendar
    ) -> DateInterval {
        let currentStart = calendar.dateInterval(
            of: .weekOfYear, for: referenceDate
        )?.start ?? calendar.startOfDay(for: referenceDate)
        let start = calendar.date(
            byAdding: .weekOfYear,
            value: offset,
            to: currentStart
        ) ?? currentStart
        let end = calendar.date(
            byAdding: .weekOfYear,
            value: 1,
            to: start
        ) ?? start.addingTimeInterval(7 * 86_400)
        return DateInterval(start: start, end: end)
    }

    /// A zero-count metric should use the same empty-state mark as
    /// distance and duration. Positive counts remain numeric.
    static func workoutCountText(_ count: Int) -> String {
        count > 0 ? String(count) : "—"
    }

    static func planPosition(
        for date: Date,
        startDate: Date,
        calendar: Calendar
    ) -> (weekIndex: Int, dayIndex: Int)? {
        let first = calendar.startOfDay(for: startDate)
        let selected = calendar.startOfDay(for: date)
        let elapsed = calendar.dateComponents(
            [.day], from: first, to: selected
        ).day ?? -1
        guard elapsed >= 0 else { return nil }
        return (weekIndex: elapsed / 7, dayIndex: elapsed % 7 + 1)
    }
}

private struct HomeWeeklyProgressDaySelection:
    Identifiable {
    var id: Date { date }

    let date: Date
    let planned: [PlannedSession]
    let communityEvents:
        [HomeScheduledCommunityEvent]
    let actual: [WorkoutSummary]
    let completedPlannedIDs: Set<UUID>
    let completedCommunityEventIDs:
        Set<String>
}

struct HomeScheduledCommunityEvent:
    Identifiable,
    Hashable
{
    let id: String
    let title: String
    let startsAt: Date
    let activityType: String
    let systemImage: String
    let detail: String
    var tournamentID: UUID? = nil
}

enum HomeWeeklyProgressSwipePolicy {
    static func weekDelta(horizontal: CGFloat, vertical: CGFloat) -> Int {
        guard horizontal.isFinite, vertical.isFinite,
              abs(horizontal) >= 65,
              abs(horizontal) >= 2 * abs(vertical) else { return 0 }
        return horizontal < 0 ? 1 : -1
    }
}

/// Week-local index, with the same calendar-day and chronological ordering
/// used by the original individual day queries. No health acquisition or
/// persistence: this is only a projection of already delivered data.
struct HomeWeeklyDayIndex<Row> {
    private let calendar: Calendar
    private let groups: [Date: [Row]]

    init(rows: [Row], calendar: Calendar, date: (Row) -> Date) {
        self.calendar = calendar
        groups = Dictionary(grouping: rows) { calendar.startOfDay(for: date($0)) }
            .mapValues { $0.sorted { date($0) < date($1) } }
    }

    func rows(on date: Date) -> [Row] {
        groups[calendar.startOfDay(for: date)] ?? []
    }
}

struct HomeWeeklyProgressStrip:
    View {
    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var strength:
        StrengthWorkoutStore
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("athlth.home.weeklyProgress.openDay")
    private var persistedOpenDay: Double = 0
    @SceneStorage("athlth.home.singleCoach.openDay")
    private var persistedCoachDay: Double = 0
    @SceneStorage("athlth.home.singleCoach.account")
    private var persistedCoachAccount = ""
    // Scene-level editor intent survives a temporarily dismissed UIKit sheet.
    @SceneStorage("athlth.home.composerActive")
    private var composerActive = false
    @SceneStorage("athlth.home.composerAccount")
    private var composerAccount = ""
    @SceneStorage("athlth.home.composerDay")
    private var composerDay: Double = 0
    @State private var showingStandaloneSessionEditor = false
    @State private var pendingComposerPresentation = false
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    private var garminAccount: UUID? {
        scenePhase == .active && session.signedIn && !session.previewModeEnabled
            ? session.profile.userID : nil
    }
    #endif


    let plan: TrainingPlan?
    let workouts: [WorkoutSummary]
    let events:
        [HomeScheduledCommunityEvent]
    var canStartWithWatch = false
    var onStartStandaloneWorkout:
        ((PlannedSession, WorkoutCaptureDevice) -> Void)? = nil
    var onResumeStandaloneWorkout: ((PlannedSession) -> Void)? = nil
    var onSendWorkoutToWatch: ((PlannedSession) -> Void)? = nil
    var onDelayWorkoutStart: ((PlannedSession, TimeInterval) -> Void)? = nil
    var onDelayWatchStart: ((PlannedSession) -> Void)? = nil

    @State private var weekOffset = 0
    private struct WeekHistoryKey: Equatable {
        let interval: DateInterval
        let calendar: Calendar
        let workouts: [WorkoutSummary]
        let events: [HomeScheduledCommunityEvent]
    }
    private struct WeekHistory {
        let workouts: [WorkoutSummary]
        let workoutIndex: HomeWeeklyDayIndex<WorkoutSummary>
        let eventIndex: HomeWeeklyDayIndex<HomeScheduledCommunityEvent>
        let runningDistanceKilometers: Double
        let durationMinutes: Double
        let strengthSessions: Int
        let runningWalkingSessions: Int
        let otherWorkouts: [WorkoutSummary]
    }
    @State private var weekHistoryMemo = ATHLTHProjectionMemo<WeekHistoryKey, WeekHistory>()

    @State private var selectedDay:
        HomeWeeklyProgressDaySelection?
    @State private var daySheetDetent: PresentationDetent = .fraction(0.78)

    private var calendar:
        Calendar {
        var value =
            Calendar.current
        value.firstWeekday = 2
        return value
    }

    var body: some View {
        // Use one current selection per day for the circles AND progress.
        // Never cache completion decisions across store updates.
        let days = visibleWeekDates.map { makeDaySelection(for: $0) }
        let counts = progressCounts(days: days)
        let progressText = ATHLTHLocalization.choose(english: "\(counts.completed) of \(counts.total)", norwegian: "\(counts.completed) av \(counts.total)")
        let progress = counts.total > 0
            ? min(Double(counts.completed) / Double(counts.total), 1) : 0
        VStack(
            alignment: .leading,
            spacing: 6
        ) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    weeklyProgressHeading(progressText: progressText)
                    Spacer(minLength: 3)
                    weekPicker
                }
                VStack(alignment: .leading, spacing: 3) {
                    weeklyProgressHeading(progressText: progressText)
                    weekPicker.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }

            ProgressView(
                value: progress
            )
            .tint(ATHLTHTrainDesign.bronze)
            .scaleEffect(
                x: 1,
                y: 0.75,
                anchor: .center
            )

            HStack(spacing: 3) {
                ForEach(days) { selection in
                    dayButton(selection)
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 28, coordinateSpace: .local)
                    .onEnded { value in
                        let delta = HomeWeeklyProgressSwipePolicy.weekDelta(
                            horizontal: value.translation.width,
                            vertical: value.translation.height
                        )
                        guard delta != 0 else { return }
                        withAnimation(.snappy(duration: 0.22)) {
                            weekOffset += delta
                        }
                    }
            )
            .accessibilityIdentifier("athlth-home-weekly-progress-days")

            Divider()
                .opacity(0.30)
                .padding(.top, 1)

            compactWeekMetrics
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(
            ATHLTHTrainDesign.paper,
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
            .stroke(
                Color.primary.opacity(0.055),
                lineWidth: 0.7
            )
        }
        .onAppear {
            _ = session.reconcileExpiredPlannedWorkouts(
                healthWorkouts: workouts,
                strengthHistory: strength.workoutHistory
            )
            restoreWorkoutComposerIfNeeded()
            if !composerActive { restoreDaySheetIfNeeded() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            _ = session.reconcileExpiredPlannedWorkouts(
                healthWorkouts: workouts,
                strengthHistory: strength.workoutHistory
            )
            restoreWorkoutComposerIfNeeded()
            if !composerActive { restoreDaySheetIfNeeded() }
        }
        .onChange(of: session.profile.userID) { _, _ in
            restoreWorkoutComposerIfNeeded()
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if signedIn { restoreWorkoutComposerIfNeeded() }
        }
        .athlthStablePresentationBoundary()
        .sheet(item: $selectedDay.keepingPresentedItemWhenInactive(scenePhase), onDismiss: {
            if pendingComposerPresentation {
                pendingComposerPresentation = false
                restoreWorkoutComposerIfNeeded()
            } else if persistedCoachDay > 0 &&
                persistedCoachAccount == session.profile.userID.uuidString {
                // The Coach is nested inside this day. A system dismissal
                // cannot discard the active navigation intent.
                if scenePhase == .active && selectedDay == nil {
                    Task { @MainActor in
                        await Task.yield()
                        restoreDaySheetIfNeeded()
                    }
                }
            } else if scenePhase == .active && !composerActive && selectedDay == nil {
                persistedOpenDay = 0
            }
        }) {
            selection in
            AnyView(HomeWeeklyProgressDaySheet(
                selection: selection,
                plan: plan,
                recentWorkouts: workouts,
                canStartWithWatch: canStartWithWatch,
                onStartStandaloneWorkout: { workout, device in
                    // Close the day sheet before the chosen recorder opens.
                    selectedDay = nil
                    persistedOpenDay = 0
                    onStartStandaloneWorkout?(workout, device)
                },
                onResumeStandaloneWorkout: onResumeStandaloneWorkout == nil ? nil : { workout in
                    selectedDay = nil
                    persistedOpenDay = 0
                    onResumeStandaloneWorkout?(workout)
                },
                onSendWorkoutToWatch: { workout in
                    selectedDay = nil
                    persistedOpenDay = 0
                    onSendWorkoutToWatch?(workout)
                },
                onDelayWorkoutStart: { workout, seconds in
                    selectedDay = nil
                    persistedOpenDay = 0
                    onDelayWorkoutStart?(workout, seconds)
                },
                onDelayWatchStart: { workout in
                    selectedDay = nil
                    persistedOpenDay = 0
                    onDelayWatchStart?(workout)
                },
                onOpenWorkout: {
                    daySheetDetent = .large
                },
                onPlanWorkout: { date in
                    openWorkoutComposer(on: date)
                }
            ))
            .presentationDetents(
                [.fraction(0.78), .large],
                selection: $daySheetDetent
            )
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(
                28
            )
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(
            isPresented: $showingStandaloneSessionEditor,
            onDismiss: { restoreWorkoutComposerIfNeeded() }
        ) {
            SessionEditorView(
                standaloneDate: ATHLTHHomeWorkoutComposerRecoveryPolicy.validComposerDate(
                    referenceInterval: composerDay, fallback: Date()
                ),
                onExit: closeWorkoutComposer
            )
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .interactiveDismissDisabled(composerActive)
        }
        .athlthStablePresentationBoundary()
        .task {
            #if targetEnvironment(simulator)
            await runWeeklyDaySmoke()
            #endif
        }
    }

    private func presentDay(_ date: Date) {
        guard !composerActive, !showingStandaloneSessionEditor, selectedDay == nil else { return }
        daySheetDetent = .fraction(0.78)
        persistedOpenDay = date.timeIntervalSince1970
        selectedDay = makeDaySelection(for: date)
    }

    #if targetEnvironment(simulator)
    @MainActor
    private func runWeeklyDaySmoke() async {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--athlth-compatibility-preview"),
              args.contains("--athlth-smoke-weekly-day"),
              !ATHLTHTrainSmokeTrace.hasRecorded("weekly-day-started") else { return }
        ATHLTHTrainSmokeTrace.record("weekly-day-started")
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        let dates = visibleWeekDates
        guard dates.count == 7, !composerActive, selectedDay == nil else { return }
        for date in dates {
            guard !Task.isCancelled, selectedDay == nil else { return }
            let weekday = calendar.component(.weekday, from: date)
            presentDay(date)
            let stage = "weekly-day-mounted-\(weekday)"
            for _ in 0..<160 {
                if Task.isCancelled { return }
                if ATHLTHTrainSmokeTrace.hasRecorded(stage) { break }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            guard ATHLTHTrainSmokeTrace.hasRecorded(stage), selectedDay != nil else { return }
            // Keep the sheet mounted beyond the initial metadata resolution.
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            selectedDay = nil
            for _ in 0..<80 {
                if Task.isCancelled { return }
                if persistedOpenDay == 0 { break }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            guard persistedOpenDay == 0 else { return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            ATHLTHTrainSmokeTrace.record("weekly-day-verified-\(weekday)")
        }
        ATHLTHTrainSmokeTrace.record("weekly-day-all-verified")
    }
    #endif

    private func openWorkoutComposer(on date: Date) {
        composerAccount = session.profile.userID.uuidString
        composerDay = Calendar.current.startOfDay(for: date)
            .timeIntervalSinceReferenceDate
        // Preserve the selected date and the fact that the editor is open even
        // when iOS discards the entire scene (not just its UIKit sheet).
        ATHLTHHomeWorkoutComposerRecoveryPolicy.save(
            accountID: session.profile.userID, day: composerDay
        )
        // A new visit begins at source choice. Existing saved drafts remain
        // available behind the explicit "Continue saved draft" option.
        ATHLTHStandaloneWorkoutDraftStore.setNavigationStage(
            .source, for: session.profile.userID
        )
        composerActive = true
        // Dismiss the day card before showing the actual editor. No sheet stack.
        persistedOpenDay = 0
        pendingComposerPresentation = true
        selectedDay = nil
    }

    private func closeWorkoutComposer() {
        if let owner = UUID(uuidString: composerAccount) {
            ATHLTHHomeWorkoutComposerRecoveryPolicy.clear(for: owner)
            ATHLTHStandaloneWorkoutDraftStore.clearNavigationStage(for: owner)
        }
        composerActive = false
        composerAccount = ""
        composerDay = 0
        pendingComposerPresentation = false
        // Also close the visible editor if the account changes or the user exits.
        showingStandaloneSessionEditor = false
    }

    private func restoreWorkoutComposerIfNeeded() {
        // @SceneStorage is opportunistic: recover the last *active* editor
        // from durable account-scoped intent after an actual app relaunch.
        guard session.signedIn else { return }
        if !composerActive,
           let intent = ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
                for: session.profile.userID
           ) {
            composerAccount = intent.accountID.uuidString
            composerDay = intent.day
            composerActive = true
        }
        guard composerActive else { return }
        guard ATHLTHHomeWorkoutComposerRecoveryPolicy.canRestore(
            account: composerAccount,
            currentAccountID: session.profile.userID,
            day: composerDay
        ) else {
            closeWorkoutComposer()
            return
        }
        guard scenePhase == .active, selectedDay == nil,
              !showingStandaloneSessionEditor else { return }
        Task { @MainActor in
            await Task.yield()
            guard composerActive, scenePhase == .active, selectedDay == nil,
                  !showingStandaloneSessionEditor else { return }
            showingStandaloneSessionEditor = true
        }
    }

    private func makeDaySelection(for date: Date) -> HomeWeeklyProgressDaySelection {
        let planned = plannedSessions(for: date)
        let actual = workoutsForDay(date)
        let events = communityEventsForDay(date)
        return HomeWeeklyProgressDaySelection(
            date: date,
            planned: planned,
            communityEvents: events,
            actual: actual,
            completedPlannedIDs: completedPlanSessionIDs(
                date: date, planned: planned
            ),
            completedCommunityEventIDs: completedCommunityEventIDs(
                date: date, events: events
            )
        )
    }

    private func restoreDaySheetIfNeeded() {
        if persistedCoachDay > 0 && persistedCoachAccount == session.profile.userID.uuidString {
            persistedOpenDay = persistedCoachDay
        }
        guard !composerActive, selectedDay == nil, persistedOpenDay > 0 else { return }
        selectedDay = makeDaySelection(
            for: Date(timeIntervalSince1970: persistedOpenDay)
        )
    }

    @ViewBuilder
    private func dayButton(
        _ selection: HomeWeeklyProgressDaySelection
    ) -> some View {
        let date = selection.date
        Button {
            // Open the latest canonical day, not a captured stale snapshot.
            presentDay(date)
        } label: {
            day(
                date,
                planned: selection.planned,
                communityEvents: selection.communityEvents,
                actual: selection.actual,
                completedIDs: selection.completedPlannedIDs,
                completedCommunityIDs: selection.completedCommunityEventIDs
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-home-week-day-\(calendar.component(.weekday, from: date))")
        .accessibilityHint(
            ATHLTHLocalization.choose(
                english: "Show workouts for this day",
                norwegian: "Vis økter for denne dagen"
            )
        )
    }

    private func day(
        _ date: Date,
        planned: [PlannedSession],
        communityEvents:
            [HomeScheduledCommunityEvent],
        actual: [WorkoutSummary],
        completedIDs: Set<UUID>,
        completedCommunityIDs:
            Set<String>
    ) -> some View {
        let plannedSession =
            planned.first {
                !completedIDs
                    .contains($0.id)
            } ??
            planned.first
        let plannedCommunityEvent =
            communityEvents.first {
                !completedCommunityIDs
                    .contains($0.id)
            } ??
            communityEvents.first
        let scheduledCount =
            planned.count +
            communityEvents.count
        let completedScheduledCount =
            completedIDs.count +
            completedCommunityIDs.count
        let allScheduledCompleted =
            scheduledCount > 0 &&
            completedScheduledCount >=
                scheduledCount
        var hasRecordedActivity = !actual.isEmpty
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        if let account = garminAccount, let snapshot = garminStore.snapshot(for: account) {
            hasRecordedActivity = hasRecordedActivity || snapshot.workouts.contains {
                calendar.isDate($0.workout.startedAt, inSameDayAs: date)
            }
        }
        #endif
        let hasUnplannedActual = scheduledCount == 0 && hasRecordedActivity
        let isCompleted =
            allScheduledCompleted ||
            hasUnplannedActual
        let isToday =
            calendar.isDateInToday(
                date
            )

        let isPast = calendar.startOfDay(for: date) < calendar.startOfDay(for: Date())
        let activityIconColor = isToday ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary

        return VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(
                        isCompleted
                            ? ATHLTHTheme
                                .vitality
                            : Color.clear
                    )

                // Only today has a gold ring. Earlier incomplete days use
                // a quiet neutral outline; upcoming days retain a dashed ring.
                if !isCompleted && !isToday {
                    Circle()
                        .stroke(
                            Color.gray.opacity(isPast ? 0.32 : 0.20),
                            style: StrokeStyle(
                                lineWidth: isPast ? 1.25 : 1,
                                dash: isPast ? [] : [3, 3]
                            )
                        )
                }

                if isCompleted {
                    Image(
                        systemName:
                            "checkmark"
                    )
                    .font(
                        .system(
                            size: 12,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        .white
                    )
                } else if let plannedSession {
                    Image(
                        systemName:
                            plannedSession
                                .kind
                                .systemImage
                    )
                    .font(
                        .system(
                            size: 12,
                            weight:
                                .semibold
                        )
                    )
                    .foregroundStyle(
                        activityIconColor
                    )
                } else if let plannedCommunityEvent {
                    Image(
                        systemName:
                            plannedCommunityEvent
                                .systemImage
                    )
                    .font(
                        .system(
                            size: 12,
                            weight:
                                .semibold
                        )
                    )
                    .foregroundStyle(
                        activityIconColor
                    )
                }
            }
            .frame(
                width: 30,
                height: 30
            )
            .overlay {
                if isToday {
                    Circle()
                        .strokeBorder(ATHLTHTheme.premiumGold, lineWidth: 2)
                        .padding(-3)
                        .allowsHitTesting(false)
                }
            }

            Text(
                dayName(date)
            )
            .font(
                .system(
                    size: 10,
                    weight:
                        isToday
                            ? .bold
                            : .medium
                )
            ).minimumScaleFactor(0.8)
            .foregroundStyle(
                isToday
                    ? ATHLTHTheme
                        .primaryText
                    : ATHLTHTheme
                        .mutedText
            )
        }
        .frame(
            maxWidth: .infinity
        )
        .contentShape(
            Rectangle()
        )
    }

    private func weeklyProgressHeading(progressText: String) -> some View {
        HStack(spacing: 7) {
            Text(ATHLTHLocalization.choose(english: "This week", norwegian: "Ukens fremdrift"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
            Text(progressText)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var weekPicker: some View {
        HStack(spacing: 2) {
            weekNavigationButton(systemImage: "chevron.left") {
                withAnimation(.snappy(duration: 0.22)) { weekOffset -= 1 }
            }
            Button {
                withAnimation(.snappy(duration: 0.22)) { weekOffset = 0 }
            } label: {
                Text(ATHLTHLocalization.choose(english: "Week", norwegian: "Uke") + " \(calendar.component(.weekOfYear, from: visibleWeekInterval.start))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(weekOffset == 0 ? ATHLTHTheme.mutedText : ATHLTHTheme.accentDeep)
                    .fixedSize()
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Return to the current week",
                norwegian: "Gå tilbake til denne uken"
            ))
            .accessibilityIdentifier("athlth-home-weekly-progress-week-label")
            weekNavigationButton(systemImage: "chevron.right") {
                withAnimation(.snappy(duration: 0.22)) { weekOffset += 1 }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityIdentifier("athlth-home-weekly-progress-week-picker")
    }

    private func weekNavigationButton(
        systemImage: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(
            action: action
        ) {
            Image(
                systemName:
                    systemImage
            )
            .font(
                .system(
                    size: 10,
                    weight: .bold
                )
            )
            .foregroundStyle(
                enabled
                    ? ATHLTHTheme
                        .primaryText
                    : ATHLTHTheme
                        .mutedText
                        .opacity(0.35)
            )
            .frame(width: 25, height: 25)
            .background(
                Color.white.opacity(
                    enabled
                        ? 0.80
                        : 0.40
                ),
                in: Circle()
            )
            .overlay {
                Circle()
                    .stroke(
                        Color.black.opacity(
                            0.045
                        ),
                        lineWidth: 0.7
                    )
            }
            .frame(width: 30, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(
            systemImage ==
                "chevron.right"
                ? ATHLTHLocalization.choose(
                    english:
                        "Next week",
                    norwegian:
                        "Neste uke"
                )
                : ATHLTHLocalization.choose(
                    english:
                        "Previous week",
                    norwegian:
                        "Forrige uke"
                )
        )
    }

    private var currentWeekInterval:
        DateInterval {
        calendar.dateInterval(
            of: .weekOfYear,
            for: Date()
        ) ??
            DateInterval(
                start:
                    calendar
                        .startOfDay(
                            for: Date()
                        ),
                duration:
                    7 * 86_400
            )
    }

    private var visibleWeekInterval:
        DateInterval {
        HomeWeeklyProgressCalendar.weekInterval(
            offset: weekOffset,
            referenceDate: Date(),
            calendar: calendar
        )
    }

    private var visibleWeekDates:
        [Date] {
        (0..<7).compactMap {
            calendar.date(
                byAdding: .day,
                value: $0,
                to:
                    visibleWeekInterval
                        .start
            )
        }
    }

    private var weekHistory: WeekHistory {
        let key = WeekHistoryKey(interval: visibleWeekInterval, calendar: calendar,
                                 workouts: workouts, events: events)
        return weekHistoryMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("HomeWeeklyHistoryIndex")
            defer { ATHLTHPerformance.end("HomeWeeklyHistoryIndex", id: signpost) }
            let visible = key.workouts.filter { key.interval.contains($0.startDate) }
            let weekEvents = key.events.filter { key.interval.contains($0.startsAt) }
            var runningMeters = 0.0
            var durationMinutes = 0.0
            var strengthSessions = 0
            var runningWalkingSessions = 0
            var otherWorkouts: [WorkoutSummary] = []
            for workout in visible {
                durationMinutes += max(workout.duration / 60, 0)
                switch workout.activity {
                case .running:
                    runningMeters += workout.distanceMeters ?? 0
                    runningWalkingSessions += 1
                case .walking:
                    runningWalkingSessions += 1
                case .strength:
                    strengthSessions += 1
                default:
                    otherWorkouts.append(workout)
                }
            }
            return WeekHistory(
                workouts: visible,
                workoutIndex: HomeWeeklyDayIndex(rows: visible, calendar: key.calendar, date: { $0.startDate }),
                eventIndex: HomeWeeklyDayIndex(rows: weekEvents, calendar: key.calendar, date: { $0.startsAt }),
                runningDistanceKilometers: runningMeters / 1_000,
                durationMinutes: durationMinutes,
                strengthSessions: strengthSessions,
                runningWalkingSessions: runningWalkingSessions,
                otherWorkouts: otherWorkouts
            )
        }
    }

    private var visibleWorkouts: [WorkoutSummary] { weekHistory.workouts }

    private var compactWeekMetrics:
        some View {
        HStack(
            spacing: visibleWeekOtherWorkouts.isEmpty ? 4 : 2
        ) {
            compactWeekMetric(
                icon: "figure.run",
                value:
                    visibleWeekRunningDistanceKilometers >
                        0
                        ? ATHLTHMetricText.kilometers(visibleWeekRunningDistanceKilometers)
                        : "—",
                accessibilityTitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Running distance",
                        norwegian:
                            "Løpedistanse"
                    )
            )

            compactWeekMetric(
                icon: "stopwatch.fill",
                value:
                    visibleWeekDurationText,
                accessibilityTitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Training time",
                        norwegian:
                            "Treningstid"
                    )
            )

            compactWeekMetric(
                icon: "dumbbell.fill",
                value:
                    HomeWeeklyProgressCalendar.workoutCountText(
                        visibleWeekStrengthSessions
                    ),
                accessibilityTitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Strength workouts",
                        norwegian:
                            "Styrkeøkter"
                    )
            )

            compactWeekMetric(
                icon: "figure.walk",
                value:
                    HomeWeeklyProgressCalendar.workoutCountText(
                        visibleWeekRunningWalkingSessions
                    ),
                accessibilityTitle:
                    ATHLTHLocalization.choose(
                        english:
                            "Running and walking workouts",
                        norwegian:
                            "Løpe- og gåøkter"
                    )
            )

            // Keep the regular four metrics unchanged unless the selected
            // week contains a different workout activity.
            if !visibleWeekOtherWorkouts.isEmpty {
                compactWeekMetric(
                    icon: visibleWeekOtherWorkoutIcon,
                    value:
                        "\(visibleWeekOtherWorkouts.count)",
                    accessibilityTitle:
                        visibleWeekOtherWorkoutTitle
                )
            }
        }
    }

    private func compactWeekMetric(
        icon: String,
        value: String,
        accessibilityTitle: String
    ) -> some View {
        let hasFifthMetric =
            !visibleWeekOtherWorkouts.isEmpty

        return HStack(
            spacing: hasFifthMetric ? 2 : 4
        ) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: hasFifthMetric ? 8 : 9,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .accentDeep
                )

            Text(value)
                .font(
                    .system(
                        size: hasFifthMetric ? 9.5 : 10.5,
                        weight: .semibold,
                        design: .rounded
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .frame(
            maxWidth: .infinity
        )
        .accessibilityElement(
            children: .ignore
        )
        .accessibilityLabel(
            accessibilityTitle
        )
        .accessibilityValue(value)
    }

    private var visibleWeekRunningDistanceKilometers: Double { weekHistory.runningDistanceKilometers }
    private var visibleWeekDurationMinutes: Double { weekHistory.durationMinutes }
    private var visibleWeekStrengthSessions: Int { weekHistory.strengthSessions }
    private var visibleWeekRunningWalkingSessions: Int { weekHistory.runningWalkingSessions }
    private var visibleWeekOtherWorkouts: [WorkoutSummary] { weekHistory.otherWorkouts }

    // Display the relevant sport when all extra sessions share one
    // activity. Different extra sports are grouped in the fifth slot.
    private var visibleWeekOtherActivity:
        WorkoutActivity? {
        let activities =
            Set(visibleWeekOtherWorkouts.map(\.activity))
        guard activities.count == 1 else {
            return nil
        }
        return activities.first
    }

    private var visibleWeekOtherWorkoutsAreSports: Bool {
        let extra = visibleWeekOtherWorkouts
        return !extra.isEmpty && extra.allSatisfy(\.isSports)
    }

    private var visibleWeekOtherWorkoutIcon:
        String {
        HomeWeeklyProgressCalendar.extraWorkoutIcon(
            activity: visibleWeekOtherActivity,
            sportsOnly: visibleWeekOtherWorkoutsAreSports
        )
    }

    private var visibleWeekOtherWorkoutTitle:
        String {
        if visibleWeekOtherWorkoutsAreSports {
            return ATHLTHLocalization.choose(
                english: "Sports sessions",
                norwegian: "Idrettsøkter"
            )
        }
        guard let activity = visibleWeekOtherActivity
        else {
            return ATHLTHLocalization.choose(
                english: "Other workouts",
                norwegian: "Andre økter"
            )
        }

        switch activity {
        case .cycling:
            return ATHLTHLocalization.choose(
                english: "Cycling workouts",
                norwegian: "Sykkeløkter"
            )
        case .swimming:
            return ATHLTHLocalization.choose(
                english: "Swimming workouts",
                norwegian: "Svømmeøkter"
            )
        case .hiking:
            return ATHLTHLocalization.choose(
                english: "Hiking workouts",
                norwegian: "Turøkter"
            )
        case .hiit:
            return "HIIT"
        case .rowing:
            return ATHLTHLocalization.choose(
                english: "Rowing workouts",
                norwegian: "Roøkter"
            )
        case .elliptical:
            return ATHLTHLocalization.choose(
                english: "Elliptical workouts",
                norwegian: "Ellipseøkter"
            )
        case .stairClimbing:
            return ATHLTHLocalization.choose(
                english: "Stair climbing workouts",
                norwegian: "Trappeøkter"
            )
        case .yoga:
            return ATHLTHLocalization.choose(
                english: "Yoga workouts",
                norwegian: "Yogaøkter"
            )
        case .coreTraining:
            return ATHLTHLocalization.choose(
                english: "Core workouts",
                norwegian: "Kjerneøkter"
            )
        case .other:
            return ATHLTHLocalization.choose(
                english: "Other workouts",
                norwegian: "Andre økter"
            )
        case .running, .walking, .strength:
            // These workouts are already represented by the four
            // standard values and cannot enter the other group.
            return ATHLTHLocalization.choose(
                english: "Other workouts",
                norwegian: "Andre økter"
            )
        }
    }

    private var visibleWeekDurationText:
        String {
        guard visibleWeekDurationMinutes >
                0
        else {
            return "—"
        }

        let total =
            Int(
                visibleWeekDurationMinutes
                    .rounded()
            )
        let hours =
            total / 60
        let minutes =
            total % 60

        if hours == 0 {
            return "\(minutes)m"
        }

        return
            minutes == 0
                ? "\(hours)\(ATHLTHMetricText.hourUnit)"
                : "\(hours)\(ATHLTHMetricText.hourUnit) \(minutes)m"
    }

    // Weekly progress is activity based: every completed workout counts,
    // while unfinished planned sessions remain in the denominator.
    private func progressCounts(days: [HomeWeeklyProgressDaySelection]) -> (completed: Int, total: Int) {
        // Preserve the existing completion and deduplication rules.
        var completed = visibleWorkouts.count
        var unfinished = 0
        let recordedStrengthIDs = Set(strength.workoutHistory.lazy.filter(\.isFinished)
            .compactMap(\.plannedSessionID))
        for selection in days {
            let planned = selection.planned
            let confirmedIDs = selection.completedPlannedIDs
            let recorded = selection.actual
            let hasStrength = recorded.contains { $0.activity == .strength }
            for item in planned where confirmedIDs.contains(item.id) {
                if let plan,
                   let linkedID = session.linkedHealthWorkoutID(planID: plan.id, sessionID: item.id),
                   recorded.contains(where: { $0.id == linkedID }) {
                    continue
                }
                if recordedStrengthIDs.contains(item.id) && hasStrength { continue }
                completed += 1
            }
            unfinished += max(planned.count - confirmedIDs.count, 0)
                + max(selection.communityEvents.count - selection.completedCommunityEventIDs.count, 0)
        }
        return (completed, completed + unfinished)
    }

    private func workoutsForDay(_ date: Date) -> [WorkoutSummary] {
        let interval = visibleWeekInterval
        if date >= interval.start && date < interval.end {
            return weekHistory.workoutIndex.rows(on: date)
        }
        // A restored day sheet may belong to a different week.
        return workouts.filter { calendar.isDate($0.startDate, inSameDayAs: date) }
            .sorted { $0.startDate < $1.startDate }
    }

    private func communityEventsForDay(_ date: Date) -> [HomeScheduledCommunityEvent] {
        let interval = visibleWeekInterval
        if date >= interval.start && date < interval.end {
            return weekHistory.eventIndex.rows(on: date)
        }
        return events.filter { calendar.isDate($0.startsAt, inSameDayAs: date) }
            .sorted { $0.startsAt < $1.startsAt }
    }

    private func completedCommunityEventIDs(
        date: Date,
        events:
            [HomeScheduledCommunityEvent]
    ) -> Set<String> {
        guard !events.isEmpty
        else {
            return []
        }

        var completed =
            Set<String>()
        var unused =
            workoutsForDay(date)

        for event in events {
            guard let index =
                    unused.firstIndex(
                        where: {
                            healthWorkout(
                                $0,
                                matchesCommunityActivity:
                                    event.activityType
                            )
                        }
                    )
            else {
                continue
            }

            completed.insert(
                event.id
            )
            unused.remove(
                at: index
            )
        }

        return completed
    }

    private func healthWorkout(
        _ workout: WorkoutSummary,
        matchesCommunityActivity
            activityType: String
    ) -> Bool {
        switch activityType {
        case "running":
            return workout.activity ==
                .running
        case "walking":
            return workout.activity ==
                .walking ||
                workout.activity ==
                    .hiking
        case "hike":
            return workout.activity ==
                .hiking ||
                workout.activity ==
                    .walking
        case "strength":
            return workout.activity ==
                .strength
        case "cycling":
            return workout.activity ==
                .cycling
        case "group_workout":
            return workout.activity ==
                .hiit ||
                workout.activity ==
                    .other
        default:
            return workout.activity ==
                .other ||
                workout.activity ==
                    .hiit ||
                workout.activity ==
                    .rowing ||
                workout.activity ==
                    .stairClimbing
        }
    }

    private func completedPlanSessionIDs(
        date: Date,
        planned: [PlannedSession]
    ) -> Set<UUID> {
        guard let plan else { return [] }

        return Set(
            planned.filter {
                session.isPlanSessionCompleted(
                    planID: plan.id,
                    sessionID: $0.id,
                    healthWorkouts: workouts,
                    strengthHistory: strength.workoutHistory
                )
            }
            .map(\.id)
        )
    }

    private func plannedSessions(
        for date: Date
    ) -> [PlannedSession] {
        // A day contains both scheduled plan workouts and independently
        // planned sessions, including workouts awaiting a friend's reply.
        let standalone = session.standalonePlannedSessions(on: date)
        guard let plan,
              !plan.weeks.isEmpty
        else {
            return standalone
        }

        // Always resolve dated plans by each session's actual calendar date,
        // not only by the plan's original day bucket. A tomorrow workout
        // recorded today must appear today, including before plan start.
        if plan.startDate != nil {
            let scheduled = session.plannedSessions(on: date, in: plan)
            let standaloneIDs = Set(standalone.map(\.id))
            return (scheduled.filter { !standaloneIDs.contains($0.id) } +
                    standalone).sorted {
                ($0.scheduledStart ?? .distantFuture) <
                    ($1.scheduledStart ?? .distantFuture)
            }
        }

        let weekIndex: Int
        let dayIndex: Int

        if let startDate = plan.startDate {
            guard let position = HomeWeeklyProgressCalendar.planPosition(
                for: date,
                startDate: startDate,
                calendar: calendar
            ) else {
                return standalone
            }
            weekIndex = position.weekIndex
            dayIndex = position.dayIndex
        } else {
            // Legacy undated plans are anchored to the current week.
            let weekStart = calendar.dateInterval(
                of: .weekOfYear,
                for: date
            )?.start ?? calendar.startOfDay(for: date)
            let elapsed = calendar.dateComponents(
                [.day],
                from: currentWeekInterval.start,
                to: weekStart
            ).day ?? 0
            guard elapsed >= 0 else { return standalone }
            weekIndex = elapsed / 7
            let weekday = calendar.component(.weekday, from: date)
            dayIndex = ((weekday + 5) % 7) + 1
        }

        guard plan.weeks.indices.contains(weekIndex) else {
            return standalone
        }

        let scheduled = plan.weeks[
            weekIndex
        ]
        .days
        .first(
            where: {
                $0.dayIndex == dayIndex
            }
        )?
        .sessions ?? []

        // Never show duplicates if a workout also exists in a plan.
        let standaloneIDs = Set(standalone.map(\.id))
        return (scheduled.filter { !standaloneIDs.contains($0.id) } +
                standalone)
            .sorted {
                ($0.scheduledStart ?? .distantFuture) <
                    ($1.scheduledStart ?? .distantFuture)
            }
    }

    private func dayName(
        _ date: Date
    ) -> String {
        switch
            calendar.component(
                .weekday,
                from: date
            ) {
        case 2:
            return ATHLTHLocalization.choose(english: "Mon", norwegian: "Man")
        case 3:
            return ATHLTHLocalization.choose(english: "Tue", norwegian: "Tir")
        case 4:
            return ATHLTHLocalization.choose(english: "Wed", norwegian: "Ons")
        case 5:
            return ATHLTHLocalization.choose(english: "Thu", norwegian: "Tor")
        case 6:
            return ATHLTHLocalization.choose(english: "Fri", norwegian: "Fre")
        case 7:
            return ATHLTHLocalization.choose(english: "Sat", norwegian: "Lør")
        default:
            return ATHLTHLocalization.choose(english: "Sun", norwegian: "Søn")
        }
    }
}

/// Reconcile the selected day's snapshot with persisted state after edits,
/// deletion and scheduling while the calendar sheet remains open.
enum ATHLTHHomePlannedDayReconciliation {
    static func current(
        selection: [PlannedSession],
        originalPlanIDs: Set<UUID>,
        persistedPlan: [PlannedSession],
        standalone: [PlannedSession]
    ) -> [PlannedSession] {
        let standaloneIDs = Set(standalone.map(\.id))
        let planByID = Dictionary(uniqueKeysWithValues:
            persistedPlan.map { ($0.id, $0) })
        // The selected day originates only from an owning plan and the
        // standalone calendar. Never retain a removed standalone from
        // the frozen selection snapshot.
        let activePlan = selection.compactMap { workout -> PlannedSession? in
            guard originalPlanIDs.contains(workout.id),
                  !standaloneIDs.contains(workout.id)
            else { return nil }
            return planByID[workout.id]
        }
        return (activePlan + standalone).sorted {
            ($0.scheduledStart ?? .distantFuture) <
                ($1.scheduledStart ?? .distantFuture)
        }
    }
}

private struct HomeWeeklyProgressDaySheet: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("athlth.home.daySheet.completedWorkoutID")
    private var persistedCompletedWorkoutID = ""
    @SceneStorage("athlth.home.singleCoach.openDay")
    private var persistedCoachDay: Double = 0
    @SceneStorage("athlth.home.singleCoach.account")
    private var persistedCoachAccount = ""
    @State private var completedWorkoutPath: [UUID] = []
    @State private var confirmingDeleteWorkoutDraft = false
    @State private var dailyFormEntry: RecoverySorenessEntry?

    private var hasWorkoutDraft: Bool {
        ATHLTHStandaloneWorkoutDraftStore.hasDraft(for: session.profile.userID)
    }

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var messaging: MessagingStore

    let selection: HomeWeeklyProgressDaySelection
    #if ATHLTH_GARMIN_PERSONAL && DEBUG
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    private var garminAccount: UUID? {
        scenePhase == .active && session.signedIn && !session.previewModeEnabled
            ? session.profile.userID : nil
    }
    #endif
    private var dayGarminRows: [GarminImportedActivity] {
        #if ATHLTH_GARMIN_PERSONAL && DEBUG
        guard let account = garminAccount, let snapshot = garminStore.snapshot(for: account) else { return [] }
        let candidates = snapshot.workouts.filter {
            Calendar.current.isDate($0.workout.startedAt, inSameDayAs: selection.date)
        }
        return candidates.filter { item in
            !selection.actual.contains { GarminHistoryMatchPolicy.possibleMatch(item.workout, summary: $0) }
        }
        #else
        return []
        #endif
    }
    let plan: TrainingPlan?
    let recentWorkouts: [WorkoutSummary]
    var canStartWithWatch = false
    var onStartStandaloneWorkout:
        ((PlannedSession, WorkoutCaptureDevice) -> Void)? = nil
    var onResumeStandaloneWorkout: ((PlannedSession) -> Void)? = nil
    var onSendWorkoutToWatch: ((PlannedSession) -> Void)? = nil
    var onDelayWorkoutStart: ((PlannedSession, TimeInterval) -> Void)? = nil
    var onDelayWatchStart: ((PlannedSession) -> Void)? = nil
    let onOpenWorkout: () -> Void
    let onPlanWorkout: (Date) -> Void

    // Build the sizable offline workout catalog only after the day sheet
    // becomes visible. It is not needed to render the chosen day's schedule.
    @State private var suggestionCatalogEntries: [WorkoutTemplateCatalogEntry] = []
    @State private var suggestionsReady = false
    @State private var showingWorkoutPicker = false
    @State private var showingSingleWorkoutCoach = false
    @State private var pendingCoachWorkout: PlannedSession?
    @State private var pendingPickedWorkout: PlannedSession?
    @State private var selectedSuggestion: PlannedSession?
    @State private var suggestionStartTime = Date()
    @State private var suggestionDefaultSelectedAt = Date()
    @State private var suggestionTimeWasEdited = false
    @State private var suggestionScheduleNeedsRefresh = false
    @State private var scheduleConfirmation: String?
    @EnvironmentObject private var tournamentCalendar: ATHLTHTournamentCalendarStore
    @EnvironmentObject private var calendarPhone: IPhoneWorkoutStore
    @EnvironmentObject private var calendarMirror: WorkoutMirroringStore
    @State private var selectedInvitationLobby: PlannedSession?
    @State private var selectedCalendarCompetition: UUID?
    @State private var selectedPlannedWorkout: PlannedSession?
    @State private var pendingPlanTracking: PlannedSession?
    @State private var selectedPlanTracking: PlannedSession?
    @State private var pendingStandaloneTracking: PlannedSession?
    @State private var selectedStandaloneTracking: PlannedSession?
    @State private var pendingCalendarEdit: PlannedSession?
    @State private var selectedCalendarEdit: PlannedSession?
    @State private var calendarEditDate = Date()
    @State private var movingPlanWorkout: PlannedSession?
    @State private var editingWorkoutTime: PlannedSession?
    @State private var editedWorkoutClock = Date()
    @State private var showingTimeEditFailure = false
    @State private var workoutPendingCancellation: PlannedSession?
    @State private var workoutPendingRemoval: PlannedSession?
    @State private var showingRemoveConfirmation = false
    @State private var showingRemovalFailure = false

    private let dayInk = ATHLTHPlanDesign.ink
    private let dayCanvas = ATHLTHPlanDesign.canvas

    private var currentPlanned: [PlannedSession] {
        let originalPlanIDs = Set(
            plan?.weeks.flatMap(\.days).flatMap(\.sessions).map(\.id) ?? []
        )
        let live: [PlannedSession] = plan.flatMap {
            session.trainingPlan(withID: $0.id)
        }?.weeks.flatMap(\.days).flatMap(\.sessions) ?? []
        return ATHLTHHomePlannedDayReconciliation.current(
            selection: selection.planned,
            originalPlanIDs: originalPlanIDs,
            persistedPlan: live,
            standalone: session.standalonePlannedSessions(on: selection.date)
        )
    }

    private var canPlanWorkout: Bool {
        HomeWeeklyProgressCalendar.canScheduleStandalone(on: selection.date)
    }

    private var hasAnyWorkoutsToday: Bool {
        !currentPlanned.isEmpty ||
        !selection.communityEvents.isEmpty ||
        !selection.actual.isEmpty || !dayGarminRows.isEmpty
    }

    private var workoutSuggestions: [PlannedSession] {
        // Reuse real recipes; prioritize diverse training types instead of
        // showing three HYROX tiles simply because they sort first.
        let saved = session.savedWorkoutTemplates
        let savedTemplateIDs = Set(saved.compactMap(\.workoutTemplateID))
        let catalog = suggestionCatalogEntries.filter {
            !savedTemplateIDs.contains($0.id)
        }
        let runs = runningLibrary.allTemplates
        let highlights: [PlannedSession] = [
            // Keep low-impact choices discoverable even when the catalog is
            // dominated by strength and hybrid sessions.
            saved.first(where: { $0.kind == .walking }),
            catalog.first(where: {
                $0.category == "strength" &&
                ($0.difficulty == "Beginner" || $0.difficulty == "Nybegynner")
            })?.plannedSession(),
            runs.first(where: { $0.isBuiltIn })?.plannedSession(),
            catalog.first(where: { $0.category == "hybrid" })?.plannedSession()
        ].compactMap { $0 }
        // Build a small, diverse candidate pool before the Coach ranks it.
        // Ranking only the first four catalog entries would bias results.
        let maxCandidates = 18
        var distinct: [PlannedSession] = []
        var names: Set<String> = []
        func append(_ workout: PlannedSession) {
            guard distinct.count < maxCandidates else { return }
            let key = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !key.isEmpty && names.insert(key).inserted {
                distinct.append(workout)
            }
        }
        for workout in highlights { append(workout) }
        for workout in saved { append(workout) }
        if distinct.count < maxCandidates {
            for entry in catalog {
                append(entry.plannedSession())
                if distinct.count == maxCandidates { break }
            }
        }
        if distinct.count < maxCandidates {
            for entry in runs {
                append(entry.plannedSession())
                if distinct.count == maxCandidates { break }
            }
        }
        if Calendar.current.isDateInToday(selection.date),
           ATHLTHDailyFormPolicy.assess(entry: dailyFormEntry, measuredScore: nil).illnessReported { return [] }
        return HomeCoachWorkoutSelection.ordered(
            distinct,
            planned: coachRelevantPlanned,
            recentKinds: recentActivityHints.sorted {
                $0.startedAt > $1.startedAt
            }.map(\.kind),
            readiness: coachReadiness,
            isToday: Calendar.current.isDateInToday(selection.date),
            recommendedKind: coachSuggestedKind
        )
    }

    private var coachSuggestedKind: WorkoutKind? {
        guard Calendar.current.isDateInToday(selection.date) else { return nil }
        let scheduled = currentPlanned.first(where: { !$0.isExplicitRestDay })
        let activity: HomeDailyRecommendationPolicy.PlannedActivity? =
            scheduled.map { workout in
                switch workout.kind {
                case .running: return .running
                case .strength: return .strength
                default: return .other
                }
            }
        return HomeDailyRecommendationPolicy.recommendation(
            readiness: coachReadiness,
            hasWorkoutToday: scheduled != nil,
            trainingLoadRatio: nil,
            plannedActivity: activity,
            plannedWorkoutTitle: scheduled?.title,
            trainingHistory: HomeDailyRecommendationPolicy.TrainingHistory.from(
                workouts: recentWorkouts
            )
        ).suggestedWorkout.kind
    }

    private var coachReadiness: HomeDailyRecommendationPolicy.Readiness {
        guard Calendar.current.isDateInToday(selection.date) else { return .unavailable }
        let measured: HomeDailyRecommendationPolicy.Readiness
        if health.recovery.score == nil { measured = .unavailable }
        else {
            switch health.recovery.state {
            case .ready: measured = .ready
            case .balanced: measured = .balanced
            case .takeItEasy: measured = .takeItEasy
            case .recover: measured = .recover
            case .buildingBaseline: measured = .unavailable
            }
        }
        return ATHLTHDailyFormPolicy.recommendationReadiness(measured, entry: dailyFormEntry)
    }

    private var coachRelevantPlanned: [PlannedSession] {
        if !currentPlanned.isEmpty { return currentPlanned }
        // The next planned training sessions inform the suggestion if the
        // selected date is empty; a historical date gets no future prediction.
        let firstDay = Calendar.current.startOfDay(for: selection.date)
        guard firstDay >= Calendar.current.startOfDay(for: Date()) else {
            return []
        }
        return (plan.flatMap { session.trainingPlan(withID: $0.id) } ?? plan)?
            .weeks.flatMap(\.days).flatMap(\.sessions)
            .filter { workout in
                guard let start = workout.scheduledStart else { return false }
                return start >= firstDay && !workout.isExplicitRestDay
            }
            .sorted { ($0.scheduledStart ?? .distantFuture) <
                      ($1.scheduledStart ?? .distantFuture) }
            .prefix(3)
            .map { $0 } ?? []
    }

    private var coachExplanation: String {
        let today = Calendar.current.isDateInToday(selection.date)
        let assessment = ATHLTHDailyFormPolicy.assess(entry: dailyFormEntry, measuredScore: nil)
        if today && (assessment.recommendation == .rest || assessment.recommendation == .lighter) {
            return assessment.explanation
        }
        if today && (coachReadiness == .recover || coachReadiness == .takeItEasy) {
            return ATHLTHLocalization.choose(
                english: "Apple Health suggests a lighter day. Only gentle sessions are proposed; your plan stays unchanged.",
                norwegian: "Apple Health tilsier en roligere dag. Bare lette økter foreslås. Treningsplanen endres ikke."
            )
        }
        if !coachRelevantPlanned.isEmpty {
            return ATHLTHLocalization.choose(
                english: "ATHLTH Coach considers your training plan and recorded workouts" +
                    (today && coachReadiness != .unavailable ? " together with today's Apple Health recovery." : "."),
                norwegian: "ATHLTH Coach vurderer treningsplanen og registrerte økter" +
                    (today && coachReadiness != .unavailable ? " sammen med dagens form fra Apple Health." : ".")
            )
        }
        return ATHLTHLocalization.choose(
            english: "Suggested from your recorded workouts. With limited data, suggestions remain general.",
            norwegian: "Forslag basert på registrerte økter. Ved lite data er forslagene generelle."
        )
    }

    private var favoriteWorkouts: [PlannedSession] {
        let ids = Set(favorites.favorites
            .filter { $0.itemType == .workout }
            .map { $0.itemID.lowercased() })
        guard !ids.isEmpty else { return [] }
        // Only materialize favorited catalog entries, not hundreds of
        // expensive templates on each sheet refresh.
        let mine = session.savedWorkoutTemplates.filter {
            ids.contains($0.id.uuidString.lowercased()) ||
            ($0.workoutTemplateID.map {
                ids.contains($0.uuidString.lowercased())
            } ?? false)
        }
        let catalog = suggestionCatalogEntries
            .filter { ids.contains($0.id.uuidString.lowercased()) }
            .map { $0.plannedSession() }
        let runs = runningLibrary.allTemplates
            .filter { ids.contains($0.id.uuidString.lowercased()) }
            .map { $0.plannedSession() }
        var seen = Set<UUID>()
        return (mine + catalog + runs).filter { workout in
            let id = workout.workoutTemplateID ?? workout.id
            return seen.insert(id).inserted
        }.prefix(5).map { $0 }
    }

    /// Training history is optional; an empty history yields a transparent,
    /// general suggestion rather than invented recovery/readiness conclusions.
    private var recentActivityHints: [ATHLTHInspirationRecentActivity] {
        recentWorkouts.compactMap { workout in
            let kind: WorkoutKind
            switch workout.activity {
            case .strength: kind = .strength
            case .running: kind = .running
            case .walking, .hiking: kind = .walking
            default: return nil
            }
            return ATHLTHInspirationRecentActivity(
                kind: kind, startedAt: workout.startDate
            )
        }
    }

    // Keep the navigation root and every presentation layer type-erased.
    // On iOS the runtime must resolve the concrete SwiftUI generic metadata
    // during sheet presentation. A single deeply nested modifier chain can
    // exhaust the main-thread stack before the first frame is displayed.
    var body: some View {
        NavigationStack(path: $completedWorkoutPath) {
            dayPresentationContent
        }
    }

    private var dayPresentationContent: AnyView {
        let removal = removalPresentation(dayNavigation)
        let recovery = sceneRecovery(removal)
        let coach = coachPresentation(recovery)
        let library = libraryPresentation(coach)
        let suggestion = suggestionPresentation(library)
        let invitation = invitationPresentation(suggestion)
        let planTracking = planTrackingPresentation(invitation)
        let standaloneTracking = standaloneTrackingPresentation(planTracking)
        let editing = calendarEditPresentation(standaloneTracking)
        let move = movePresentation(editing)
        let time = timePresentation(move)
        let cancellation = cancellationPresentation(time)
        let planned = plannedWorkoutPresentation(cancellation)
        return supplementalLoading(planned)
    }

    private var dayNavigation: AnyView {
        AnyView(
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text(selection.date.formatted(
                        .dateTime.weekday(.wide).day().month(.wide)
                    ))
                    .font(.system(size: 24, weight: .semibold, design: .serif))
                    .foregroundStyle(dayInk)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
                    .padding(.bottom, 4)

                    dayActionHeader

                    if let scheduleConfirmation {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Scheduled: ", norwegian: "Planlagt: "
                            ) + scheduleConfirmation,
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(red: 0.23, green: 0.45, blue: 0.36))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(red: 0.90, green: 0.96, blue: 0.93),
                                    in: RoundedRectangle(cornerRadius: 13))
                    }

                    if hasAnyWorkoutsToday {
                        todaysWorkoutList
                    } else {
                        emptyTodayCard
                    }

                    // Populate recommendations after the sheet has opened.
                    // The day schedule itself never waits for library or chat.
                    if suggestionsReady {
                        workoutSuggestionSection
                        favoriteWorkoutSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 22)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(dayCanvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { workoutID in
                if let workout = selection.actual.first(where: { $0.id == workoutID }) {
                    completedWorkoutDestination(workout)
                        .onAppear(perform: onOpenWorkout)
                }
            }
            .onAppear {
                dailyFormEntry = RecoverySorenessStore(accountID: session.profile.userID).todayEntry
                restoreCompletedWorkoutIfNeeded()
                restoreSingleCoachIfNeeded()
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--athlth-smoke-weekly-day") {
                    let weekday = Calendar.current.component(.weekday, from: selection.date)
                    ATHLTHTrainSmokeTrace.record("weekly-day-mounted-\(weekday)")
                }
                #endif
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.dailyCheckInDidUpdate"))) { _ in
                dailyFormEntry = RecoverySorenessStore(accountID: session.profile.userID).todayEntry
            }
            .onChange(of: completedWorkoutPath) { _, next in
                if scenePhase == .active {
                    persistedCompletedWorkoutID = next.last?.uuidString ?? ""
                }
            }
        )
    }

    private func removalPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(isPresented: $showingRemoveConfirmation, onDismiss: {
                workoutPendingRemoval = nil
            }) {
                VStack(spacing: 18) {
                    Capsule()
                        .fill(Color.black.opacity(0.12))
                        .frame(width: 38, height: 5)
                        .padding(.top, 10)

                    Image(systemName: "calendar.badge.minus")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(ATHLTHTheme.planGoldInk)
                        .frame(width: 58, height: 58)
                        .background(ATHLTHTheme.planPaleGold.opacity(0.55), in: Circle())

                    VStack(spacing: 8) {
                        Text(ATHLTHLocalization.choose(
                            english: "Remove from calendar?",
                            norwegian: "Fjerne fra kalenderen?"
                        ))
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                        .foregroundStyle(dayInk)

                        if let workoutPendingRemoval {
                            Text(workoutPendingRemoval.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(dayInk)
                                .lineLimit(2)
                        }

                        Text(ATHLTHLocalization.choose(
                            english: "Only this scheduled workout will be removed. Your completed activities and saved workouts are kept.",
                            norwegian: "Bare denne planlagte økten fjernes. Fullførte aktiviteter og lagrede økter beholdes."
                        ))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(spacing: 10) {
                        Button {
                            guard let workout = workoutPendingRemoval else {
                                showingRemoveConfirmation = false
                                return
                            }
                            showingRemoveConfirmation = false
                            removePlannedWorkout(workout)
                        } label: {
                            Text(ATHLTHLocalization.choose(
                                english: "Remove workout", norwegian: "Fjern økten"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .foregroundStyle(.white)
                            .background(Color(red: 0.66, green: 0.29, blue: 0.27),
                                        in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showingRemoveConfirmation = false
                        } label: {
                            Text(ATHLTHLocalization.choose(
                                english: "Keep workout", norwegian: "Behold økten"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .foregroundStyle(dayInk)
                            .background(Color.black.opacity(0.045),
                                        in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 25)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
                .background(dayCanvas.ignoresSafeArea())
                .presentationDetents([.height(370)])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(30)
            }
            .alert(ATHLTHLocalization.choose(
                english: "Could not remove workout",
                norwegian: "Kunne ikke fjerne økten"
            ), isPresented: $showingRemovalFailure) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "The plan changed, or the workout is already completed. Open the calendar again.",
                    norwegian: "Planen er endret, eller økten er allerede fullført. Åpne kalenderen på nytt."
                ))
            }
        )
    }

    private func sceneRecovery(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    if let id = completedWorkoutPath.last {
                        persistedCompletedWorkoutID = id.uuidString
                    }
                } else {
                    restoreCompletedWorkoutIfNeeded()
                    restoreSingleCoachIfNeeded()
                }
            }
        )
    }

    private var hasOpenSingleCoach: Bool {
        persistedCoachDay > 0 &&
            persistedCoachAccount == session.profile.userID.uuidString &&
            Calendar.current.isDate(Date(timeIntervalSince1970: persistedCoachDay), inSameDayAs: selection.date)
    }

    private func restoreSingleCoachIfNeeded() {
        guard scenePhase == .active, hasOpenSingleCoach, !showingSingleWorkoutCoach else { return }
        Task { @MainActor in
            await Task.yield()
            guard scenePhase == .active, hasOpenSingleCoach, !showingSingleWorkoutCoach else { return }
            showingSingleWorkoutCoach = true
        }
    }

    private func closeSingleCoach() {
        persistedCoachDay = 0
        persistedCoachAccount = ""
        showingSingleWorkoutCoach = false
    }

    private func coachPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(isPresented: $showingSingleWorkoutCoach.keepingPresentedWhenInactive(scenePhase), onDismiss: {
                if let picked = pendingCoachWorkout {
                    pendingCoachWorkout = nil
                    presentSuggestion(picked)
                } else if hasOpenSingleCoach {
                    restoreSingleCoachIfNeeded()
                }
            }) {
                AIProgramBuilderView(
                    mode: .generate,
                    singleWorkoutDate: selection.date,
                    onSingleWorkoutSelected: { workout in
                        pendingCoachWorkout = workout
                        closeSingleCoach()
                    },
                    onSingleWorkoutClosed: closeSingleCoach
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
        )
    }

    private func libraryPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(isPresented: $showingWorkoutPicker, onDismiss: {
                if let pending = pendingPickedWorkout {
                    pendingPickedWorkout = nil
                    presentSuggestion(pending)
                }
            }) {
                PlanWorkoutPickerView { workout in
                    pendingPickedWorkout = workout
                }
            }
        )
    }

    private func suggestionPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $selectedSuggestion) { workout in
                suggestionDetail(workout)
                    .presentationDetents([.fraction(0.74), .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
            }
        )
    }

    private func invitationPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $selectedInvitationLobby) { workout in
                NavigationStack {
                    PlannedWorkoutLobbyView(workout: workout, onStartWorkout: onStartStandaloneWorkout == nil ? nil : { selected, device in
                        guard selected.cancelledAt == nil, session.recordedTimes(for: selected.id)?.endedAt == nil else { return }
                        selectedInvitationLobby = nil
                        onStartStandaloneWorkout?(selected, device)
                    }, calendarOverview: true, onResumeWorkout: canResumeCalendarWorkout(workout) ? {
                        selectedInvitationLobby = nil
                        onResumeStandaloneWorkout?(workout)
                    } : nil)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: Binding(get: { selectedCalendarCompetition != nil }, set: { if !$0 { selectedCalendarCompetition = nil } })) {
                if let id = selectedCalendarCompetition, let tournament = tournamentCalendar.tournament(for: id) {
                    NavigationStack { ATHLTHTournamentLiveDetailView(tournament: tournament, calendarOverview: true) }
                        .presentationDetents([.fraction(0.85), .large])
                }
            }
            // A planned workout opens as a card over the calendar rather
            // than pushing another page inside the day sheet.
        )
    }

    private func planTrackingPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $selectedPlanTracking) { workout in
                if let planID = HomeWeeklyProgressCalendar.containingPlanID(
                    for: workout, in: plan
                ) {
                    PlannedWorkoutDetailView(
                        planID: planID,
                        workout: workout,
                        isHealthCompleted: false
                    )
                    .presentationDetents([.fraction(0.85), .large])
                }
            }
        )
    }

    private func standaloneTrackingPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $selectedStandaloneTracking) { workout in
                HomeWeeklyStandaloneWorkoutDetailView(
                    workout: workout,
                    onStartWorkout: onStartStandaloneWorkout
                )
                .presentationDetents([.fraction(0.85), .large])
            }
        )
    }

    private func calendarEditPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content.fullScreenCover(item: $selectedCalendarEdit) { workout in
                calendarWorkoutEditor(workout)
            }
        )
    }

    private func calendarWorkoutEditor(_ workout: PlannedSession) -> some View {
        let recipe = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        let extras = ATHLTHWorkoutPlannerExtras(
            gearIDs: workout.gearIDs,
            spotifyPlaylist: workout.spotifyPlaylist,
            spotifyAutoplayOnStart: workout.spotifyAutoplayOnStart,
            spotifyIntervalTrack: workout.spotifyIntervalTrack,
            audioCoachConfiguration: workout.audioCoachConfiguration,
            routeAlertConfiguration: workout.routeAlertConfiguration,
            ghostTargetDurationSeconds: workout.ghostTargetDurationSeconds,
            ghostUpdates: workout.ghostUpdates,
            intervalGhostConfiguration: recipe.compactMap(\.intervalGhostConfiguration).first
        )
        return WorkoutTemplateBuilderView(
            initialTitle: workout.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? workout.kind.title : workout.title,
            initialBlocks: recipe,
            initialRouteID: workout.routeID,
            initialDurationOverrideMinutes: workout.durationMinutes,
            initialExtras: extras,
            draftContext: "calendar-edit.\(session.profile.userID.uuidString).\(workout.id.uuidString)",
            sourceTemplateID: workout.workoutTemplateID,
            plannedDate: workout.scheduledStart ?? selection.date,
            initialActivity: ATHLTHPlannedWorkoutType.from(workout),
            initialStudioAdvanced: recipe.contains(where: { $0.groupKind != nil || $0.individualSetTargets != nil }),
            onScheduledTimeChanged: { calendarEditDate = $0 },
            onAddStandalone: { edited in
                saveCalendarEdit(edited, original: workout)
            },
            onValidateSave: { _ in
                if HomeWeeklyProgressCalendar.containingPlanID(for: workout, in: plan) != nil,
                   !Calendar.current.isDate(calendarEditDate, inSameDayAs: workout.scheduledStart ?? selection.date) {
                    return ATHLTHLocalization.choose(
                        english: "Use Move workout to change the day of a workout in a training plan.",
                        norwegian: "Bruk Flytt økt for å endre dagen til en økt i treningsplanen."
                    )
                }
                return nil
            },
            saveButtonTitle: ATHLTHLocalization.choose(
                english: "Save changes", norwegian: "Lagre endringer"
            )
        )
    }

    private func currentCalendarEditRecord(_ workout: PlannedSession) -> PlannedSession? {
        if let planID = HomeWeeklyProgressCalendar.containingPlanID(for: workout, in: plan) {
            return session.trainingPlan(withID: planID)?.weeks.flatMap(\.days)
                .flatMap(\.sessions).first(where: { $0.id == workout.id })
        }
        return session.standalonePlannedSessions.first(where: { $0.id == workout.id })
    }

    private func saveCalendarEdit(_ edited: PlannedSession, original: PlannedSession) -> Bool {
        guard let live = currentCalendarEditRecord(original),
              canModifyPlannedWorkout(live),
              !canResumeCalendarWorkout(live),
              ATHLTHStructuredCaptureAdmission.activeWorkoutID != live.id,
              live == original else { return false }

        // Update the persisted identity, not the newly constructed builder
        // snapshot. Keep invitation metadata, reminders, notes and alerts.
        var updated = live
        updated.title = edited.title
        updated.kind = edited.kind
        updated.workoutCategory = edited.workoutCategory
        updated.durationMinutes = edited.durationMinutes
        updated.routeID = edited.routeID
        updated.scheduledStart = calendarEditDate
        updated.workoutBlocks = edited.workoutBlocks
        updated.exercises = edited.exercises
        updated.runningWorkout = nil
        updated.runningWorkouts = nil
        updated.gearIDs = edited.gearIDs
        updated.spotifyPlaylist = edited.spotifyPlaylist
        updated.spotifyAutoplayOnStart = edited.spotifyAutoplayOnStart
        updated.spotifyIntervalTrack = edited.spotifyIntervalTrack
        updated.audioCoachConfiguration = edited.audioCoachConfiguration
        updated.routeAlertConfiguration = edited.routeAlertConfiguration
        updated.ghostTargetDurationSeconds = edited.ghostTargetDurationSeconds
        updated.ghostUpdates = edited.ghostUpdates
        if let planID = HomeWeeklyProgressCalendar.containingPlanID(for: live, in: plan) {
            session.updateSession(updated, inPlan: planID)
        } else {
            session.updateStandalonePlannedSession(updated)
        }
        return currentCalendarEditRecord(updated) == updated
    }

    private func movePresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $movingPlanWorkout) { workout in
                if let planID = HomeWeeklyProgressCalendar.containingPlanID(for: workout, in: plan) {
                    ATHLTHScheduledPlanWorkoutMoveSheet(planID: planID, workoutID: workout.id)
                        .presentationDetents([.medium, .large])
                }
            }
        )
    }

    private func timePresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $editingWorkoutTime) { workout in
                timeOnlyEditor(for: workout)
                    .presentationDetents([.height(420)])
                    .presentationDragIndicator(.hidden)
            }
            .alert(
                ATHLTHLocalization.choose(
                    english: "Could not change the time",
                    norwegian: "Kunne ikke endre tidspunkt"
                ),
                isPresented: $showingTimeEditFailure
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "This workout may have started, been completed, or changed elsewhere.",
                    norwegian: "Økten kan være startet, fullført eller endret et annet sted."
                ))
            }
        )
    }

    private func cancellationPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Cancel this workout?",
                    norwegian: "Avlyse denne økten?"
                ),
                isPresented: Binding(
                    get: { workoutPendingCancellation != nil },
                    set: { if !$0 { workoutPendingCancellation = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(
                    ATHLTHLocalization.choose(
                        english: "Cancel workout", norwegian: "Avlys økten"
                    ),
                    role: .destructive
                ) {
                    if let workout = workoutPendingCancellation {
                        _ = session.cancelPlannedWorkout(
                            workout.id,
                            healthWorkouts: recentWorkouts,
                            strengthHistory: strength.workoutHistory
                        )
                    }
                    workoutPendingCancellation = nil
                }
                Button(ATHLTHLocalization.choose(
                    english: "Keep workout", norwegian: "Behold økten"
                ), role: .cancel) { workoutPendingCancellation = nil }
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "The workout remains on the calendar as cancelled. Training history is unchanged.",
                    norwegian: "Økten blir stående som avlyst. Treningshistorikken endres ikke."
                ))
            }
        )
    }

    private func plannedWorkoutPresentation(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .sheet(item: $selectedPlannedWorkout, onDismiss: {
                selectedPlanTracking = pendingPlanTracking
                pendingPlanTracking = nil
                selectedStandaloneTracking = pendingStandaloneTracking
                pendingStandaloneTracking = nil
                selectedCalendarEdit = pendingCalendarEdit
                pendingCalendarEdit = nil
            }) { workout in
                let isPlanWorkout = HomeWeeklyProgressCalendar.containingPlanID(
                    for: workout, in: plan
                ) != nil
                HomeDailyRecommendedWorkoutSheet(
                    workout: workout,
                    isPlanWorkout: isPlanWorkout,
                    canStartWithWatch: canStartWithWatch,
                    onOpenPlannedWorkout: {
                        openWorkoutDetailsAfterSheet(workout)
                    },
                    onStartOnPhone: {
                        guard canLaunchPlannedWorkout(workout) else { return }
                        selectedPlannedWorkout = nil
                        onStartStandaloneWorkout?(workout, .iPhone)
                    },
                    onStartOnWatch: {
                        guard canLaunchPlannedWorkout(workout), canStartWithWatch else { return }
                        selectedPlannedWorkout = nil
                        onStartStandaloneWorkout?(workout, .appleWatch)
                    },
                    onSendToWatch: onSendWorkoutToWatch == nil ? nil : {
                        guard canLaunchPlannedWorkout(workout), canStartWithWatch else { return }
                        selectedPlannedWorkout = nil
                        onSendWorkoutToWatch?(workout)
                    },
                    onDelayOnPhone: onDelayWorkoutStart == nil ? nil : { seconds in
                        guard canLaunchPlannedWorkout(workout) else { return }
                        selectedPlannedWorkout = nil
                        onDelayWorkoutStart?(workout, seconds)
                    },
                    onDelayOnWatch: onDelayWatchStart == nil ? nil : {
                        guard canLaunchPlannedWorkout(workout), canStartWithWatch else { return }
                        selectedPlannedWorkout = nil
                        onDelayWatchStart?(workout)
                    },
                    isCalendarWorkout: true,
                    canStart: canLaunchPlannedWorkout(workout),
                    isCancelled: isCancelledPlannedWorkout(workout),
                    isCompleted: selection.completedPlannedIDs.contains(workout.id) || session.recordedTimes(for: workout.id)?.endedAt != nil,
                    onResume: canResumeCalendarWorkout(workout) ? {
                        selectedPlannedWorkout = nil
                        onResumeStandaloneWorkout?(workout)
                    } : nil,
                    onEdit: canModifyPlannedWorkout(workout)
                        ? { openCalendarWorkoutEditor(workout) } : nil,
                    onCancel: canModifyPlannedWorkout(workout)
                        ? {
                            _ = session.cancelPlannedWorkout(
                                workout.id,
                                healthWorkouts: recentWorkouts,
                                strengthHistory: strength.workoutHistory
                            )
                            selectedPlannedWorkout = nil
                        } : nil,
                    onDelete: canRemovePlannedWorkout(workout)
                        ? { removePlannedWorkout(workout) } : nil
                )
                .presentationDetents([.fraction(0.85), .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
        )
    }

    private func supplementalLoading(_ content: AnyView) -> AnyView {
        AnyView(
            content
            .task {
                // Allow the sheet presentation and first schedule frame to
                // finish before constructing hundreds of template records.
                do {
                    try await Task.sleep(for: .milliseconds(240))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }

                let catalog = WorkoutTemplateCatalogStore()
                guard !Task.isCancelled else { return }
                suggestionCatalogEntries = catalog.entries
                suggestionsReady = true
                await favorites.refresh()

                // Refresh supplemental recommendations and shared messages
                // after first paint; never gate the day's initial UI on I/O.
                async let refreshWorkouts: Void = catalog.refresh()
                async let refreshMessages: Void = messaging.refresh(force: true)
                _ = await (refreshWorkouts, refreshMessages)
                guard !Task.isCancelled else { return }
                suggestionCatalogEntries = catalog.entries
                session.syncApprovedSharedWorkouts(from: messaging.recentMessages)
            }
        )
    }

    private func restoreCompletedWorkoutIfNeeded() {
        guard completedWorkoutPath.isEmpty,
              let id = UUID(uuidString: persistedCompletedWorkoutID),
              selection.actual.contains(where: { $0.id == id })
        else { return }
        completedWorkoutPath = [id]
        onOpenWorkout()
    }

    /// Today's plan is a fixed section, not a mode. A single explicit
    /// action launches the existing full workout planner immediately.
    private var dayActionHeader: some View {
        HStack(spacing: 12) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Today's workout",
                    norwegian: "Dagens økt"
                ),
                systemImage: "calendar"
            )
            .font(.system(size: 11, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(ATHLTHPlanDesign.accentInk)

            Spacer(minLength: 6)

            if canPlanWorkout {
                Button { onPlanWorkout(selection.date) } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: hasWorkoutDraft ? "Continue draft" : "Plan new",
                            norwegian: hasWorkoutDraft ? "Fortsett utkast" : "Planlegg ny"
                        ),
                        systemImage: hasWorkoutDraft ? "clock.arrow.circlepath" : "plus"
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(ATHLTHPlanDesign.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Opens the workout planner for this day",
                    norwegian: "Åpner øktplanleggeren direkte for denne dagen"
                ))
                if hasWorkoutDraft {
                    Button {
                        confirmingDeleteWorkoutDraft = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                        in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Delete workout draft", norwegian: "Slett øktutkast"
                    ))
                    .accessibilityIdentifier("athlth-home-delete-workout-draft")
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Delete unfinished workout?",
                norwegian: "Slette uferdig treningsøkt?"
            ),
            isPresented: $confirmingDeleteWorkoutDraft,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Delete draft", norwegian: "Slett utkast"
            ), role: .destructive) {
                ATHLTHStandaloneWorkoutDraftStore.discard(
                    for: session.profile.userID
                )
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Only the unfinished draft will be deleted. Scheduled workouts are unaffected.",
                norwegian: "Bare det uferdige utkastet slettes. Planlagte økter beholdes."
            ))
        }
    }

    /// The empty day is an invitation to discover, not a second planning menu.
    /// "Planlegg ny" above already handles manual workout creation.
    private var emptyTodayCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(ATHLTHLocalization.choose(
                        english: "NO PLANNED WORKOUT",
                        norwegian: "INGEN PLANLAGT ØKT"
                    ))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(dayInk.opacity(0.57))

                    Text(ATHLTHLocalization.choose(
                        english: "You have no workout planned today",
                        norwegian: "Du har ingen planlagt økt i dag"
                    ))
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .foregroundStyle(dayInk)
                    .fixedSize(horizontal: false, vertical: true)

                    Text(ATHLTHLocalization.choose(
                        english: "Choose a suggestion below, or let Coach plan a workout for you.",
                        norwegian: "Velg et forslag nedenfor, eller la Coach planlegge en økt for deg."
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(dayInk.opacity(0.64))
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 43, weight: .ultraLight))
                    .foregroundStyle(dayInk.opacity(0.34))
                    .frame(width: 91, height: 93)
                    .background(
                        LinearGradient(
                            colors: [
                                ATHLTHPlanDesign.selectedSurface,
                                ATHLTHPlanDesign.warmSurface.opacity(0.6)
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 24)
                    )
                    .accessibilityHidden(true)
            }

            if canPlanWorkout {
                Button {
                    persistedCoachAccount = session.profile.userID.uuidString
                    persistedCoachDay = selection.date.timeIntervalSince1970
                    showingSingleWorkoutCoach = true
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(ATHLTHLocalization.choose(
                            english: "Let Coach plan a workout", norwegian: "La Coach planlegge en økt"
                        ))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(dayInk)
                    .padding(.horizontal, 15)
                    .frame(height: 46)
                    .background(
                        ATHLTHPlanDesign.warmSurface,
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Open the Coach workout builder",
                    norwegian: "Åpner Coach for å planlegge en tilpasset økt"
                ))
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [ATHLTHPlanDesign.surface,
                         ATHLTHPlanDesign.warmSurface.opacity(0.35)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ), in: RoundedRectangle(cornerRadius: 23)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .strokeBorder(ATHLTHPlanDesign.warmDivider.opacity(0.65), lineWidth: 0.8)
        }
    }

    private var workoutSuggestionSection: some View {
        // Computing plannedSession() for a catalog entry can be costly.
        // Resolve recommendations once per view pass, not once for empty
        // checking and again for ForEach.
        let suggestions = workoutSuggestions
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "ATHLTH Coach · Suggested workouts",
                    norwegian: "ATHLTH Coach · Forslag til økter"
                ))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(dayInk)
                Spacer()
                Button {
                    showingWorkoutPicker = true
                } label: {
                    HStack(spacing: 4) {
                        Text(ATHLTHLocalization.choose(english: "See all", norwegian: "Se alle"))
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(dayInk.opacity(0.7))
                }
                .buttonStyle(.plain)
            }

            Text(coachExplanation)
                .font(.system(size: 11))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            if suggestions.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Explore the Workouts library to find ready-made sessions.",
                    norwegian: "Utforsk Workouts-biblioteket for ferdige treningsøkter."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(suggestions.enumerated()), id: \.offset) { index, workout in
                            Button {
                                presentSuggestion(workout)
                            } label: {
                                suggestionTile(workout, index: index)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .contentMargins(.trailing, 4)
            }
        }
    }

    private var favoriteWorkoutSection: some View {
        let saved = favoriteWorkouts
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "star.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(ATHLTHLocalization.choose(
                    english: "Favorites", norwegian: "Favoritter"
                ))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(dayInk)
                Spacer()
            }

            if saved.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Workouts marked as favorites in your library appear here.",
                    norwegian: "Økter du har merket som favoritter i biblioteket, vises her."
                ))
                .font(.system(size: 11))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 9) {
                        ForEach(Array(saved.enumerated()), id: \.offset) { index, workout in
                            Button {
                                presentSuggestion(workout)
                            } label: {
                                suggestionTile(workout, index: index)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.top, 4)
    }

    /// Keep the compact Coach/Favorites tiles at their existing height,
    /// giving the time footer guaranteed space instead of clipping it.
    private enum CoachSuggestionTileLayout {
        static let width: CGFloat = 148
        static let height: CGFloat = 191
        static let imageHeight: CGFloat = 62
        static let detailsHeight: CGFloat = height - imageHeight
    }

    private func suggestionTile(_ workout: PlannedSession, index: Int) -> some View {
        let isStrength = workout.workoutCategory == "strength" || workout.kind == .strength
        let isRun = workout.workoutCategory == "running" || workout.kind == .running
        // A single calm branded accent connects the suggestion rail to
        // the warm Training Plan surfaces; category stays clear in text.
        let accent = ATHLTHPlanDesign.accentInk
        let symbol = workout.workoutCategory == "hybrid"
            ? "figure.run.square.stack.fill" : workout.kind.systemImage
        let category = isStrength
            ? ATHLTHLocalization.choose(english: "STRENGTH", norwegian: "STYRKE")
            : isRun ? ATHLTHLocalization.choose(english: "RUNNING", norwegian: "LØPING")
            : workout.kind == .walking
                ? ATHLTHLocalization.choose(english: "WALKING", norwegian: "GÅING")
                : "HYBRID"
        let imageName = isStrength ? "StrengthQuickHero"
            : isRun ? "GoalRunning"
            : workout.kind == .walking ? "GoalWalking" : "TrainHero"

        return VStack(alignment: .leading, spacing: 0) {
            Image(imageName)
                .resizable()
                .scaledToFill()
                .frame(
                    width: CoachSuggestionTileLayout.width,
                    height: CoachSuggestionTileLayout.imageHeight
                )
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    // Keep the badge inside the photo, not over the
                    // category label when the photo becomes shorter.
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 34, height: 34)
                        .background(.regularMaterial,
                                    in: RoundedRectangle(cornerRadius: 11))
                        .padding(.leading, 10)
                        .padding(.bottom, 5)
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(dayInk)
                        .frame(width: 30, height: 30)
                        .background(.white, in: Circle())
                        .padding(9)
                }

            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(category)
                        .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
                        .tracking(1.1)
                        .foregroundStyle(accent)

                    Text(workout.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(dayInk)
                        .lineLimit(2)
                        .minimumScaleFactor(0.88)
                        .frame(height: 36, alignment: .topLeading)

                    Text(workout.notes?.components(separatedBy: "\n").first ?? "")
                        .font(.system(size: 11))
                        .foregroundStyle(dayInk.opacity(0.62))
                        .lineLimit(2)
                        .frame(height: 28, alignment: .topLeading)
                }
                Spacer(minLength: 2)
                // Pin this footer inside the available detail area. It
                // must not be pushed below the card by title or notes.
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text(workout.durationMinutes.map { "~\($0) min" } ??
                         ATHLTHLocalization.choose(english: "Workout", norwegian: "Økt"))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(dayInk.opacity(0.67))
                .frame(height: 18)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 9)
            .frame(
                width: CoachSuggestionTileLayout.width,
                height: CoachSuggestionTileLayout.detailsHeight,
                alignment: .topLeading
            )
        }
        .frame(
            width: CoachSuggestionTileLayout.width,
            height: CoachSuggestionTileLayout.height
        )
        .background(ATHLTHPlanDesign.surface,
                    in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHPlanDesign.warmDivider, lineWidth: 0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Review and plan this workout",
            norwegian: "Se detaljer og planlegg denne økten"
        ))
    }

    private var todaysWorkoutList: some View {
        VStack(alignment: .leading, spacing: 9) {
            // The fixed "Dagens økt" header already identifies this
            // section; avoid repeating "I dag" below the action button.
            if !currentPlanned.isEmpty {
                ForEach(currentPlanned) { workout in
                    plannedRow(workout)
                }
            }

            if !selection.communityEvents.isEmpty {
                sectionTitle(ATHLTHLocalization.choose(
                    english: "Events", norwegian: "Arrangementer"
                ))
                ForEach(selection.communityEvents) { event in
                    if let id = event.tournamentID, tournamentCalendar.tournament(for: id) != nil {
                        Button { selectedCalendarCompetition = id } label: { communityEventRow(event) }.buttonStyle(.plain)
                    } else { communityEventRow(event) }
                }
            }

            if !selection.actual.isEmpty || !dayGarminRows.isEmpty {
                sectionTitle(ATHLTHLocalization.choose(
                    english: "Completed workouts", norwegian: "Utførte økter"
                ))
                ForEach(selection.actual) { workout in
                    NavigationLink(value: workout.id) {
                        actualRow(workout)
                    }
                    .buttonStyle(.plain)
                }
                #if ATHLTH_GARMIN_PERSONAL && DEBUG
                if let account = garminAccount {
                    ForEach(dayGarminRows, id: \.workout.id) { activity in
                        NavigationLink {
                            GarminReadOnlyWorkoutDetail(accountID: account, activityID: activity.workout.id)
                        } label: {
                            GarminExistingWorkoutRow(item: activity, possibleDuplicate: false)
                                .padding(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                #endif
            }
        }
        .padding(12)
        .athlthPlanCard(radius: 20)
    }

    private func presentSuggestion(_ workout: PlannedSession) {
        let now = Date()
        suggestionDefaultSelectedAt = now
        suggestionTimeWasEdited = false
        suggestionScheduleNeedsRefresh = false
        suggestionStartTime = HomeWorkoutSuggestionPlanner.defaultStart(
            on: selection.date, now: now
        ) ?? now
        selectedSuggestion = workout
    }

    /// A DatePicker configured for time-only selection may return a clock time
    /// attached to a different day. Rebuild it on the tapped calendar day.
    private var resolvedSuggestionStart: Date? {
        HomeWorkoutSuggestionPlanner.scheduledStart(
            on: selection.date, clockTime: suggestionStartTime
        )
    }

    private var suggestionTimePickerBinding: Binding<Date> {
        Binding(
            get: { suggestionStartTime },
            set: { newTime in
                // Only actual DatePicker input counts as a manual choice.
                // Programmatic defaults/reset must retain the 15-minute grace.
                suggestionStartTime = newTime
                suggestionTimeWasEdited = true
            }
        )
    }

    private var canScheduleSuggestion: Bool {
        guard canPlanWorkout, let start = resolvedSuggestionStart else { return false }
        return HomeWorkoutSuggestionPlanner.canSchedule(
            on: selection.date,
            at: start,
            automaticSelectionCreatedAt: suggestionTimeWasEdited
                ? nil : suggestionDefaultSelectedAt
        )
    }

    private func scheduleSuggestedWorkout(_ workout: PlannedSession) {
        guard canScheduleSuggestion, let start = resolvedSuggestionStart else {
            // If the sheet was left open past the grace period, allow the
            // athlete to refresh the time instead of silently doing nothing.
            suggestionScheduleNeedsRefresh = true
            return
        }
        let copy = HomeWorkoutSuggestionPlanner.independentSession(
            from: workout, start: start
        )
        session.addStandalonePlannedSession(copy)
        // Return to the selected day with the new session visibly listed.
        scheduleConfirmation = workout.title
        selectedSuggestion = nil
    }

    private func suggestionDetail(_ workout: PlannedSession) -> some View {
        let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        let category = workout.workoutCategory ??
            (workout.kind == .strength ? "strength" :
             workout.kind == .running ? "running" :
             workout.kind == .walking ? "walking" : "hybrid")
        let symbol = category == "hybrid"
            ? "figure.run.square.stack.fill" : workout.kind.systemImage

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(
                            english: "ADD TO CALENDAR", norwegian: "LEGG TIL I KALENDER"
                        ))
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(ATHLTHTheme.accentDeep)

                        Text(selection.date.formatted(
                            .dateTime.weekday(.wide).day().month(.wide)
                        ))
                        .font(.system(size: 23, weight: .semibold, design: .rounded))
                        .foregroundStyle(dayInk)
                    }
                    .padding(.bottom, 2)

                    HStack(alignment: .top, spacing: 13) {
                        Image(systemName: symbol)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 52, height: 52)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                        in: RoundedRectangle(cornerRadius: 16))

                        VStack(alignment: .leading, spacing: 5) {
                            Text(ATHLTHLocalization.choose(
                                english: "FROM WORKOUTS", norwegian: "FRA WORKOUTS"
                            ))
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(ATHLTHTheme.accentDeep)

                            Text(workout.title)
                                .font(.system(size: 21, weight: .semibold, design: .rounded))
                                .foregroundStyle(dayInk)
                                .fixedSize(horizontal: false, vertical: true)

                            if let notes = workout.notes, !notes.isEmpty {
                                Text(notes)
                                    .font(.system(size: 13))
                                    .foregroundStyle(dayInk.opacity(0.68))
                                    .lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 23))
                    .overlay {
                        RoundedRectangle(cornerRadius: 23)
                            .strokeBorder(dayInk.opacity(0.065), lineWidth: 0.8)
                    }

                    HStack(spacing: 8) {
                        Label(
                            category == "hybrid" ? "Hybrid" : workout.kind.title,
                            systemImage: symbol
                        )
                        if let duration = workout.durationMinutes {
                            Label("~\(duration) min", systemImage: "clock")
                        }
                        if !blocks.isEmpty {
                            Label(
                                "\(blocks.count) " + ATHLTHLocalization.choose(
                                    english: "steps", norwegian: "deler"
                                ),
                                systemImage: "square.stack"
                            )
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(dayInk.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.77)

                    if canPlanWorkout {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(spacing: 8) {
                                Image(systemName: "calendar.badge.clock")
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                Text(ATHLTHLocalization.choose(
                                    english: "When do you want to train?",
                                    norwegian: "Når vil du trene?"
                                ))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(dayInk)
                            }

                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "TIME", norwegian: "TIDSPUNKT"
                                    ))
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(1.1)
                                    .foregroundStyle(dayInk.opacity(0.55))
                                    Text(selection.date.formatted(
                                        .dateTime.day().month(.wide)
                                    ))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(dayInk)
                                }
                                Spacer()
                                DatePicker(
                                    ATHLTHLocalization.choose(
                                        english: "Time", norwegian: "Klokkeslett"
                                    ),
                                    selection: suggestionTimePickerBinding,
                                    displayedComponents: .hourAndMinute
                                )
                                .datePickerStyle(.compact)
                                .labelsHidden()
                                .tint(dayInk)
                            }

                            if !canScheduleSuggestion {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label(ATHLTHLocalization.choose(
                                        english: "Choose a future time or update the suggested time.",
                                        norwegian: "Velg et fremtidig klokkeslett eller oppdater foreslått tid."
                                    ), systemImage: "clock.badge.exclamationmark")
                                    .font(.caption)
                                    .foregroundStyle(Color(red: 0.59, green: 0.34, blue: 0.25))

                                    Button {
                                        let now = Date()
                                        suggestionDefaultSelectedAt = now
                                        suggestionStartTime =
                                            HomeWorkoutSuggestionPlanner.defaultStart(
                                                on: selection.date, now: now
                                            ) ?? now
                                        suggestionTimeWasEdited = false
                                    } label: {
                                        Label(ATHLTHLocalization.choose(
                                            english: "Use suggested time",
                                            norwegian: "Bruk foreslått tidspunkt"
                                        ), systemImage: "arrow.clockwise")
                                        .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                }
                            }
                        }
                        .padding(17)
                        .background(.white, in: RoundedRectangle(cornerRadius: 22))
                    }

                    NavigationLink {
                        ScrollView {
                            ATHLTHWorkoutRecipePreview(
                                title: workout.title,
                                summary: workout.notes ?? "",
                                category: category,
                                symbol: symbol,
                                difficulty: nil,
                                durationMinutes: workout.durationMinutes,
                                blocks: blocks
                            )
                            .padding(18)
                        }
                        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                        .navigationTitle(ATHLTHLocalization.choose(
                            english: "Workout details", norwegian: "Øktdetaljer"
                        ))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "list.bullet.rectangle")
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                            Text(ATHLTHLocalization.choose(
                                english: "See the full workout",
                                norwegian: "Se hele treningsøkten"
                            ))
                            .font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(dayInk)
                        .padding(15)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)

                    Text(ATHLTHLocalization.choose(
                        english: "This creates a separate calendar session. Your active training plan is not changed.",
                        norwegian: "Økten legges til som en egen kalenderøkt. Den aktive treningsplanen endres ikke."
                    ))
                    .font(.caption)
                    .foregroundStyle(dayInk.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(dayCanvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Plan workout", norwegian: "Planlegg økt"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Close", norwegian: "Lukk"
                    )) {
                        selectedSuggestion = nil
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canPlanWorkout {
                    Button {
                        scheduleSuggestedWorkout(workout)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Add workout to this day",
                            norwegian: "Legg økten til denne dagen"
                        ), systemImage: "calendar.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(dayInk)
                    .disabled(!canScheduleSuggestion)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.regularMaterial)
                }
            }
            .alert(
                ATHLTHLocalization.choose(
                    english: "The suggested time has passed",
                    norwegian: "Det foreslåtte tidspunktet er passert"
                ),
                isPresented: $suggestionScheduleNeedsRefresh
            ) {
                Button(ATHLTHLocalization.choose(
                    english: "Use current suggested time",
                    norwegian: "Bruk foreslått tidspunkt nå"
                )) {
                    let now = Date()
                    suggestionDefaultSelectedAt = now
                    suggestionStartTime =
                        HomeWorkoutSuggestionPlanner.defaultStart(
                            on: selection.date, now: now
                        ) ?? now
                    suggestionTimeWasEdited = false
                }
                Button(ATHLTHLocalization.choose(
                    english: "Cancel", norwegian: "Avbryt"
                ), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Update the time before adding this workout.",
                    norwegian: "Oppdater klokkeslettet før du legger til økten."
                ))
            }
        }
    }

    private func sectionTitle(
        _ title: String
    ) -> some View {
        Text(title.uppercased())
            .font(
                .system(
                    size: 10,
                    weight: .bold
                )
            ).minimumScaleFactor(0.8)
            .tracking(1.0)
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .padding(.top, 4)
    }

    private func isCancelledPlannedWorkout(_ workout: PlannedSession) -> Bool {
        if workout.cancelledAt != nil { return true }
        guard let planID = HomeWeeklyProgressCalendar.containingPlanID(
            for: workout, in: plan
        ) else { return false }
        return session.isPlanSessionSkipped(
            planID: planID, sessionID: workout.id
        )
    }

    private func canModifyPlannedWorkout(_ workout: PlannedSession) -> Bool {
        guard !workout.isExplicitRestDay,
              workout.trainTogetherMode == nil,
              workout.cancelledAt == nil,
              session.recordedTimes(for: workout.id) == nil,
              !selection.completedPlannedIDs.contains(workout.id),
              !isCancelledPlannedWorkout(workout)
        else { return false }
        if let planID = HomeWeeklyProgressCalendar.containingPlanID(
            for: workout, in: plan
        ) {
            return session.linkedHealthWorkoutID(
                planID: planID, sessionID: workout.id
            ) == nil &&
            !session.isPlanSessionManuallyCompleted(
                planID: planID, sessionID: workout.id
            ) &&
            !session.isPlanSessionCompleted(
                planID: planID, sessionID: workout.id,
                healthWorkouts: recentWorkouts,
                strengthHistory: strength.workoutHistory
            )
        }
        return session.standalonePlannedSessions.contains { $0.id == workout.id }
    }

    private func openCalendarWorkoutEditor(_ workout: PlannedSession) {
        guard let live = currentCalendarEditRecord(workout),
              canModifyPlannedWorkout(live),
              !canResumeCalendarWorkout(live) else { return }
        calendarEditDate = live.scheduledStart ?? selection.date
        if selectedPlannedWorkout != nil {
            pendingCalendarEdit = live
            selectedPlannedWorkout = nil
        } else {
            selectedCalendarEdit = live
        }
    }

    private func openWorkoutDetailsAfterSheet(_ workout: PlannedSession) {
        let isPlan = HomeWeeklyProgressCalendar.containingPlanID(
            for: workout, in: plan
        ) != nil
        if selectedPlannedWorkout != nil {
            if isPlan { pendingPlanTracking = workout }
            else { pendingStandaloneTracking = workout }
            selectedPlannedWorkout = nil
        } else if isPlan {
            selectedPlanTracking = workout
        } else {
            selectedStandaloneTracking = workout
        }
    }

    private func editTimeOfWorkout(_ workout: PlannedSession) {
        guard canModifyPlannedWorkout(workout) else { return }
        editedWorkoutClock = workout.scheduledStart ??
            HomeWorkoutSuggestionPlanner.defaultStart(
                on: selection.date
            ) ?? selection.date
        editingWorkoutTime = workout
    }

    private func timeOnlyEditor(for workout: PlannedSession) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 15) {
                Text(workout.title)
                    .font(.headline)
                    .foregroundStyle(dayInk)
                    .lineLimit(2)
                Text(selection.date.formatted(
                    .dateTime.weekday(.wide).day().month(.wide)
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                DatePicker(
                    ATHLTHLocalization.choose(
                        english: "New start time", norwegian: "Nytt klokkeslett"
                    ),
                    selection: $editedWorkoutClock,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.wheel)
                .labelsHidden()
                .tint(ATHLTHPlanDesign.accentInk)

                Button {
                    let saved = session.changePlannedWorkoutClock(
                        workout.id,
                        on: workout.scheduledStart ?? selection.date,
                        to: editedWorkoutClock,
                        healthWorkouts: recentWorkouts,
                        strengthHistory: strength.workoutHistory
                    )
                    editingWorkoutTime = nil
                    if !saved { showingTimeEditFailure = true }
                } label: {
                    Text(ATHLTHLocalization.choose(
                        english: "Save time", norwegian: "Lagre tidspunkt"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 47)
                    .background(dayInk, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
            .padding(20)
            .background(dayCanvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Change time", norwegian: "Endre klokkeslett"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { editingWorkoutTime = nil }
                }
            }
        }
        .accessibilityIdentifier("athlth-home-edit-workout-time")
    }

    /// Allow removing unfinished workouts from any calendar day, including
    /// dates in the past. Scheduling new workouts still requires a future day.
    /// Real activity history and completed plan results must remain intact.
    private func canRemovePlannedWorkout(_ workout: PlannedSession) -> Bool {
        guard workout.trainTogetherMode == nil,
              session.recordedTimes(for: workout.id) == nil,
              !selection.completedPlannedIDs.contains(workout.id)
        else { return false }

        if let planID = HomeWeeklyProgressCalendar.containingPlanID(
            for: workout, in: plan
        ) {
            return session.linkedHealthWorkoutID(
                planID: planID, sessionID: workout.id
            ) == nil &&
            !session.isPlanSessionManuallyCompleted(
                planID: planID, sessionID: workout.id
            ) &&
            !session.isPlanSessionCompleted(
                planID: planID, sessionID: workout.id,
                healthWorkouts: recentWorkouts,
                strengthHistory: strength.workoutHistory
            )
        }
        return session.standalonePlannedSessions.contains { $0.id == workout.id }
    }

    private func removePlannedWorkout(_ workout: PlannedSession) {
        guard canRemovePlannedWorkout(workout) else {
            showingRemovalFailure = true
            return
        }

        if session.standalonePlannedSessions.contains(where: { $0.id == workout.id }) {
            session.removeStandalonePlannedSession(workout.id)
            scheduleConfirmation = nil
            return
        }

        // The current plan and its version, not the calendar's old selection,
        // determine deletion. Plan Studio also blocks completed or skipped
        // sessions and cancels the reminder without deleting history.
        guard let planID = HomeWeeklyProgressCalendar.containingPlanID(
            for: workout, in: plan
        ),
              let livePlan = session.trainingPlan(withID: planID),
              let day = livePlan.weeks.flatMap(\.days).first(where: {
                  $0.sessions.contains(where: { $0.id == workout.id })
              }),
              session.removePlanStudioWorkout(
                  planID: planID,
                  workoutID: workout.id,
                  dayID: day.id,
                  expectedVersion: livePlan.version,
                  healthWorkouts: recentWorkouts,
                  strengthHistory: strength.workoutHistory
              )
        else {
            showingRemovalFailure = true
            return
        }
        scheduleConfirmation = nil
    }

    private func canResumeCalendarWorkout(_ workout: PlannedSession) -> Bool {
        guard session.signedIn, onResumeStandaloneWorkout != nil, !isCancelledPlannedWorkout(workout),
              session.recordedTimes(for: workout.id)?.endedAt == nil else { return false }
        let owner = session.profile.userID
        return (calendarPhone.recordingAccountID == owner && calendarPhone.active?.plannedSessionID == workout.id) ||
            (strength.recordingAccountID == owner && strength.activeWorkout?.plannedSessionID == workout.id) ||
            ATHLTHStructuredCaptureAdmission.activeWorkoutID == workout.id ||
            calendarMirror.matchesCalendarWorkout(workout.id, owner: owner)
    }

    /// Resolve the live plan/standalone record before advertising a start.
    /// A completed, skipped, deleted or invited session never gains a second start.
    private func canLaunchPlannedWorkout(_ workout: PlannedSession) -> Bool {
        guard onStartStandaloneWorkout != nil,
              !workout.isExplicitRestDay,
              workout.trainTogetherMode == nil,
              session.recordedTimes(for: workout.id) == nil,
              !isCancelledPlannedWorkout(workout),
              !selection.completedPlannedIDs.contains(workout.id)
        else { return false }
        if let planID = HomeWeeklyProgressCalendar.containingPlanID(
            for: workout, in: session.activePlan
        ) {
            return !session.isPlanSessionSkipped(
                planID: planID, sessionID: workout.id
            ) && !session.isPlanSessionCompleted(
                planID: planID, sessionID: workout.id,
                healthWorkouts: recentWorkouts,
                strengthHistory: strength.workoutHistory
            )
        }
        return session.standalonePlannedSessions.contains {
            $0.id == workout.id
        }
    }

    private func plannedRow(_ workout: PlannedSession) -> some View {
        HStack(spacing: 6) {
            if canModifyPlannedWorkout(workout) {
                Button { editTimeOfWorkout(workout) } label: {
                    plannedTimeLabel(workout)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Change scheduled time",
                    norwegian: "Endre klokkeslett"
                ))
                .accessibilityIdentifier("athlth-home-day-edit-time")
            } else {
                plannedTimeLabel(workout)
            }

            Button {
                if workout.trainTogetherMode != nil {
                    selectedInvitationLobby = workout
                } else {
                    selectedPlannedWorkout = workout
                }
            } label: {
                plannedRowContent(workout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Open the planned workout",
                norwegian: "Åpne den planlagte økten"
            ))

            if canModifyPlannedWorkout(workout) || canRemovePlannedWorkout(workout) || canLaunchPlannedWorkout(workout) {
                Menu {
                    if canModifyPlannedWorkout(workout) {
                        Button {
                            openCalendarWorkoutEditor(workout)
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Edit workout",
                                norwegian: "Rediger økt"
                            ), systemImage: "pencil")
                        }
                        if let planID = HomeWeeklyProgressCalendar.containingPlanID(for: workout, in: plan),
                           let livePlan = session.trainingPlan(withID: planID),
                           let original = ATHLTHTrainWorkoutMovePolicy.originalDate(for: workout.id, in: livePlan),
                           original >= Calendar.current.startOfDay(for: .now),
                           ATHLTHTrainWorkoutMovePolicy.allowedDates(startDate: livePlan.startDate, weekCount: livePlan.weeks.count) != nil {
                            Button {
                                movingPlanWorkout = workout
                            } label: {
                                Label(ATHLTHLocalization.choose(english: "Move workout", norwegian: "Flytt økt"), systemImage: "calendar.badge.clock")
                            }
                        }
                        Button {
                            workoutPendingCancellation = workout
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Cancel workout",
                                norwegian: "Avlys økt"
                            ), systemImage: "calendar.badge.minus")
                        }
                    }
                    if canRemovePlannedWorkout(workout) {
                        Button(role: .destructive) {
                            workoutPendingRemoval = workout
                            showingRemoveConfirmation = true
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Delete workout",
                                norwegian: "Slett økt"
                            ), systemImage: "trash")
                        }
                    }
                    if canLaunchPlannedWorkout(workout) {
                        // Keep the start actions together at the bottom.
                        // Explicit order prevents the system from reversing
                        // actions depending on the menu's attachment edge.
                        if canModifyPlannedWorkout(workout) || canRemovePlannedWorkout(workout) {
                            Divider()
                        }
                        if canStartWithWatch {
                            Button {
                                guard canLaunchPlannedWorkout(workout), canStartWithWatch else { return }
                                onStartStandaloneWorkout?(workout, .appleWatch)
                            } label: {
                                Label(ATHLTHLocalization.choose(
                                    english: "Start on Apple Watch", norwegian: "Start fra Apple Watch"
                                ), systemImage: "applewatch")
                            }
                        }
                        Button {
                            guard canLaunchPlannedWorkout(workout) else { return }
                            onStartStandaloneWorkout?(workout, .iPhone)
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Start on iPhone", norwegian: "Start fra iPhone"
                            ), systemImage: "iphone")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .menuOrder(.fixed)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout actions", norwegian: "Økthandlinger"))
                .accessibilityIdentifier("athlth-home-day-workout-actions")
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(LinearGradient(
                    colors: [
                        ATHLTHPlanDesign.surface,
                        ATHLTHPlanDesign.warmSurface.opacity(0.38)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.warmDivider.opacity(0.7),
                              lineWidth: 0.7)
        }
    }

    private func plannedTimeLabel(_ workout: PlannedSession) -> some View {
        let recordedTimes = session.recordedTimes(for: workout.id)
        return VStack(alignment: .leading, spacing: 3) {
            Text((recordedTimes?.startedAt ?? workout.scheduledStart)?
                .formatted(date: .omitted, time: .shortened) ?? "—:—")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if let end = recordedTimes?.endedAt {
                Text("–" + end.formatted(
                    date: .omitted, time: .shortened
                ))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if canModifyPlannedWorkout(workout) {
                Image(systemName: "pencil")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
        }
        .monospacedDigit()
        .frame(width: 50, alignment: .leading)
        .frame(minHeight: 43)
        .padding(.leading, 10)
        .accessibilityElement(children: .combine)
    }

    private func plannedRowContent(_ workout: PlannedSession) -> some View {
        let recordedTimes = session.recordedTimes(for: workout.id)
        let completed = !workout.isExplicitRestDay &&
            (selection.completedPlannedIDs.contains(workout.id) ||
             recordedTimes?.endedAt != nil)
        return HStack(spacing: 10) {
            Image(systemName:
                completed ? "checkmark" :
                workout.isExplicitRestDay ? "moon.stars.fill" :
                workout.kind.systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(completed
                    ? ATHLTHPlanDesign.surface
                    : ATHLTHPlanDesign.accentInk)
                .frame(width: 34, height: 34)
                .background(completed ? ATHLTHTheme.vitality :
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 4) {
                Text(workout.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(2)

                Text(plannedDetail(workout))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)

                if workout.trainTogetherMode != nil && !completed {
                    Label(ATHLTHLocalization.choose(
                        english: "Friend invited · open lobby",
                        norwegian: "Venn invitert · åpne lobby"
                    ), systemImage: "person.2")
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
            Spacer(minLength: 0)
            // Ordinary scheduled sessions need no redundant status label.
            // Preserve meaningful exceptions (including rest and completion).
            if completed || isCancelledPlannedWorkout(workout) || workout.isExplicitRestDay || recordedTimes != nil {
                Text(completed
                    ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført")
                    : isCancelledPlannedWorkout(workout)
                        ? ATHLTHLocalization.choose(english: "Cancelled", norwegian: "Avlyst")
                        : workout.isExplicitRestDay
                            ? ATHLTHLocalization.choose(english: "Rest", norwegian: "Hvile")
                            : ATHLTHLocalization.choose(english: "In progress", norwegian: "Pågår"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(completed
                        ? ATHLTHTheme.vitality
                        : ATHLTHPlanDesign.secondaryInk)
            }
        }
        .padding(.leading, 10)
        .padding(.vertical, 9)
        .padding(.trailing, 8)
    }

    private func communityEventRow(
        _ event:
            HomeScheduledCommunityEvent
    ) -> some View {
        let completed =
            selection
                .completedCommunityEventIDs
                .contains(
                    event.id
                )

        return HStack(spacing: 9) {
            Text(event.startsAt.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(width: 49, alignment: .leading)

            Image(
                systemName:
                    completed
                        ? "checkmark"
                        : event.systemImage
            )
            .font(
                .system(
                    size: 13,
                    weight: .bold
                )
            )
            .foregroundStyle(
                completed
                    ? .white
                    : ATHLTHTheme
                        .accentDeep
            )
            .frame(
                width: 32,
                height: 32
            )
            .background(
                completed
                    ? ATHLTHTheme
                        .vitality
                    : ATHLTHTheme
                        .accentSoft,
                in: Circle()
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(event.title)
                    .font(
                        .subheadline
                            .weight(
                                .semibold
                            )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )
                    .lineLimit(2)

                Text(event.detail)
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                    .lineLimit(1)
            }

            Spacer()

            Text(
                completed
                    ? ATHLTHLocalization.choose(
                        english:
                            "Completed",
                        norwegian:
                            "Fullført"
                    )
                    : ATHLTHLocalization.choose(
                        english:
                            "Event",
                        norwegian:
                            "Event"
                    )
            )
            .font(
                .caption2.weight(
                    .semibold
                )
            )
            .foregroundStyle(
                completed
                    ? ATHLTHTheme
                        .vitality
                    : ATHLTHTheme
                        .mutedText
            )
        }
        .padding(9)
        .background(
            Color.white.opacity(0.92),
            in: RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
        )
    }

    @ViewBuilder
    private func completedWorkoutDestination(
        _ summary: WorkoutSummary
    ) -> some View {
        // Both the workout created in ATHLTH and its HealthKit record may
        // carry the same HealthKit UUID. Prefer the ATHLTH strength log
        // so sets, exercises, weights and personal records are available.
        let strengthLog = completedStrengthLog(for: summary)
        let workout = strengthLog.map {
            SocialPublishableWorkout(strengthWorkout: $0)
        } ?? SocialPublishableWorkout(summary: summary)

        switch workout.activity {
        case .strength:
            if let strengthLog {
                HomeActivityStrengthDetailView(
                    workout: workout,
                    strengthWorkout: strengthLog
                )
            } else {
                // HealthKit-only strength sessions have no ATHLTH sets or
                // exercise log. Show their actual HealthKit metrics instead
                // of displaying empty set counts in the strength editor.
                WorkoutHistoryDetailView(workout: workout)
            }
        case .running, .walking, .hiking:
            HomeActivityRunDetailView(
                workout: workout,
                initialDetail: nil,
                initialAIInsight: nil
            )
        default:
            WorkoutHistoryDetailView(workout: workout)
        }
    }

    // Planned sessions keep their original compact time, duration,
    // distance and exercise summary. This helper was inadvertently removed
    // while the completed-workout cards were upgraded.
    private func plannedDetail(
        _ workout: PlannedSession
    ) -> String {
        if workout.isExplicitRestDay {
            return ATHLTHLocalization.choose(
                english: "Training-free day", norwegian: "Treningsfri dag"
            )
        }
        var parts: [String] = []

        if let minutes = workout.durationMinutes {
            parts.append("\(minutes) min")
        }

        if let distance = workout.targetDistanceKilometers {
            parts.append(
                ATHLTHMetricText.kilometers(distance)
            )
        }

        if !workout.exercises.isEmpty {
            parts.append(
                ATHLTHLocalization.format(
                    english: "%d exercises",
                    norwegian: "%d øvelser",
                    workout.exercises.count
                )
            )
        }

        return parts.isEmpty
            ? workout.kind.title
            : parts.joined(separator: " · ")
    }

    private func completedStrengthLog(for workout: WorkoutSummary) -> StrengthWorkoutLog? {
        guard workout.activity == .strength else { return nil }
        return strength.workoutHistory.first {
            $0.isFinished &&
            ($0.id == workout.id ||
             $0.healthMetrics.healthKitWorkoutUUID == workout.id)
        }
    }

    private func actualRow(
        _ workout: WorkoutSummary
    ) -> some View {
        let strengthLog = completedStrengthLog(for: workout)
        let metrics = HomeCompletedWorkoutPresentation.metrics(
            for: workout, strengthLog: strengthLog
        )
        let startedAt = strengthLog?.startedAt ?? workout.startDate
        let endedAt = strengthLog?.endedAt ?? workout.endDate
        let finishedAt = HomeCompletedWorkoutPresentation.finishTimeLabel(
            startDate: startedAt, endDate: endedAt
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(startedAt.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHPlanDesign.ink)

                    if let finishedAt {
                        Text(finishedAt)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                .frame(width: 79, alignment: .leading)

                Image(systemName: workout.activity.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 34, height: 34)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(
                            cornerRadius: 14,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        workout.activity == .running && workout.isIndoor == true
                            ? ATHLTHLocalization.choose(
                                english: "Treadmill",
                                norwegian: "Tredemølle"
                            )
                            : HomeCompletedWorkoutPresentation.title(
                                for: workout.activity
                            )
                    )
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)

                    if let location = HomeCompletedWorkoutPresentation.locationLabel(
                        for: workout, strengthLog: strengthLog
                    ) {
                        Text(location)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink.opacity(0.85))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 5)

                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(ATHLTHTheme.vitality)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .accessibilityLabel(
                    ATHLTHLocalization.choose(
                        english: "Completed. Open details",
                        norwegian: "Fullført. Åpne detaljer"
                    )
                )
            }

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 7),
                    count: workout.activity == .strength ? 3 : 2
                ),
                alignment: .leading,
                spacing: 7
            ) {
                ForEach(metrics) { metric in
                    HStack(spacing: 6) {
                        Image(systemName: metric.icon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 14)

                        Text(metric.text)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 29)
                    .background(
                        ATHLTHPlanDesign.warmSurface.opacity(0.55),
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )
                }
            }
        }
        .padding(12)
        .background(
            ATHLTHPlanDesign.surface,
            in: RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
            .stroke(ATHLTHPlanDesign.warmDivider.opacity(0.7), lineWidth: 0.7)
        }
        .accessibilityElement(children: .combine)
    }

}

// The HealthKit summary intentionally contains no set count or average
// heart rate. Show only values that were actually recorded; do not invent
// strength stats or pulse measurements for compact Home cards.
struct HomeCompletedWorkoutMetric: Identifiable {
    let id: String
    let icon: String
    let text: String
}

enum HomeCompletedWorkoutPresentation {
    static func title(
        for activity: WorkoutActivity,
        norwegian: Bool = ATHLTHLocalization.isNorwegian
    ) -> String {
        guard norwegian else { return activity.rawValue }
        switch activity {
        case .running: return "Løping"
        case .walking: return "Gåtur"
        case .cycling: return "Sykling"
        case .swimming: return "Svømming"
        case .hiking: return "Fottur"
        case .strength: return "Styrke"
        case .hiit: return "Intervalltrening"
        case .rowing: return "Roing"
        case .elliptical: return "Ellipsemaskin"
        case .stairClimbing: return "Trappetrening"
        case .yoga: return "Yoga"
        case .coreTraining: return "Kjernetrening"
        case .other: return "Trening"
        }
    }

    /// Present an explicit finish time instead of an easily overlooked clock range.
    /// Invalid or unavailable end times must never be shown as recorded finishes.
    static func finishTimeLabel(
        startDate: Date,
        endDate: Date,
        norwegian: Bool = ATHLTHLocalization.isNorwegian
    ) -> String? {
        guard endDate > startDate else { return nil }
        let label = norwegian ? "Ferdig" : "Finished"
        return "\(label) \(endDate.formatted(date: .omitted, time: .shortened))"
    }

    static func locationLabel(
        for workout: WorkoutSummary,
        strengthLog: StrengthWorkoutLog? = nil,
        norwegian: Bool = ATHLTHLocalization.isNorwegian
    ) -> String? {
        switch strengthLog == nil ? workout.isIndoor : true {
        case .some(true):
            return norwegian ? "Inne" : "Indoor"
        case .some(false):
            return norwegian ? "Ute" : "Outdoor"
        case .none:
            return nil
        }
    }

    static func metrics(
        for workout: WorkoutSummary,
        strengthLog: StrengthWorkoutLog? = nil,
        norwegian: Bool = ATHLTHLocalization.isNorwegian
    ) -> [HomeCompletedWorkoutMetric] {
        var items: [HomeCompletedWorkoutMetric] = []
        let strengthPresentation = strengthLog.map {
            SocialPublishableWorkout(strengthWorkout: $0)
        }
        let seconds = strengthPresentation?.duration ?? workout.duration
        if seconds.isFinite && seconds >= 0 {
            let minutes = max(Int((seconds / 60).rounded()), 0)
            let duration: String
            if minutes >= 60 {
                let hours = minutes / 60
                let remaining = minutes % 60
                duration = norwegian
                    ? "\(hours) t \(remaining) min"
                    : "\(hours) h \(remaining) min"
            } else {
                duration = "\(minutes) min"
            }
            items.append(.init(
                id: "duration",
                icon: "clock",
                text: duration
            ))
        }

        if let count = strengthPresentation?.strengthExerciseCount, count > 0 {
            items.append(.init(
                id: "exercises",
                icon: "dumbbell.fill",
                text: ATHLTHLocalization.format(
                    english: "%d exercises",
                    norwegian: "%d øvelser",
                    count
                )
            ))
        }

        if let meters = workout.distanceMeters,
           meters.isFinite, meters > 0 {
            let kilometers = meters / 1_000
            let formatted = kilometers.formatted(
                .number
                    .precision(.fractionLength(1))
                    .locale(Locale(identifier: norwegian ? "nb_NO" : "en_US"))
            )
            items.append(.init(
                id: "distance",
                icon: "point.topleft.down.curvedto.point.bottomright.up",
                text: "\(formatted) km"
            ))

            if seconds.isFinite, seconds > 0, kilometers >= 0.25 {
                switch workout.activity {
                case .running, .walking, .hiking:
                    let paceSeconds = seconds / kilometers
                    if paceSeconds.isFinite &&
                       paceSeconds >= 120 &&
                       paceSeconds <= 2_700 {
                        let rounded = Int(paceSeconds.rounded())
                        let time = String(
                            format: "%d:%02d",
                            rounded / 60, rounded % 60
                        )
                        items.append(.init(
                            id: "pace",
                            icon: "speedometer",
                            text: "\(time) min/km"
                        ))
                    }
                case .cycling:
                    let kilometersPerHour = kilometers / (seconds / 3_600)
                    if kilometersPerHour.isFinite,
                       kilometersPerHour > 0,
                       kilometersPerHour <= 120 {
                        let speed = kilometersPerHour.formatted(
                            .number
                                .precision(.fractionLength(1))
                                .locale(Locale(identifier: norwegian ? "nb_NO" : "en_US"))
                        )
                        items.append(.init(
                            id: "speed",
                            icon: "speedometer",
                            text: "\(speed) " + (norwegian ? "km/t" : "km/h")
                        ))
                    }
                default:
                    break
                }
            }
        }

        if let energy = workout.activeEnergyKilocalories
            ?? strengthPresentation?.activeEnergyKilocalories,
           energy.isFinite, energy > 0 {
            items.append(.init(
                id: "energy",
                icon: "flame",
                text: "\(Int(energy.rounded())) kcal"
            ))
        }

        return items
    }
}

/// Explicit device override applies to this launch only, never user settings.
enum ATHLTHHomeQuickCaptureChoice: String {
    case automatic, iPhone, appleWatch

    /// Pairing/installation, not reachability, determines the choices.
    func displayedChoice(watchConfigured: Bool, preferred: WorkoutCapturePreference = .automatic) -> Self {
        guard watchConfigured, self != .iPhone else { return .iPhone }
        if self == .automatic && preferred == .iPhone { return .iPhone }
        return .appleWatch
    }

    func toggled(watchConfigured: Bool, preferred: WorkoutCapturePreference = .automatic) -> Self {
        guard watchConfigured else { return self }
        return displayedChoice(watchConfigured: true, preferred: preferred) == .appleWatch ? .iPhone : .appleWatch
    }

    static func configuredWatch(paired: Bool?, installed: Bool?, previous: Bool) -> Bool {
        if paired == false || installed == false { return false }
        if paired == true && installed == true { return true }
        // Transient WCSession activation is not a device disconnection.
        return previous
    }

    func resolve(watchAvailable: Bool) -> WorkoutCaptureDevice? {
        switch self {
        case .automatic: return watchAvailable ? .appleWatch : .iPhone
        case .iPhone: return .iPhone
        case .appleWatch: return watchAvailable ? .appleWatch : nil
        }
    }
}

/// A small, local-only entry card; the Train tab owns all setup and capture.
struct ATHLTHHomeQuickStartCard: View {
    typealias Category = ATHLTHTrainAllWorkoutCategoriesSheet.Category
    static let compactHeight: CGFloat = 108
    /// Beside the wider calendar on iPhone.
    static let compactWidth: CGFloat = 150
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let accountID: UUID
    let isActive: Bool
    let occupied: Bool
    let watchPaired: Bool?
    let watchInstalled: Bool?
    let onSelect: (Category, ATHLTHHomeQuickCaptureChoice) -> Void
    let onAll: () -> Void

    @State private var loadedOwner: UUID?
    @State private var capturePreference: ATHLTHHomeQuickCaptureChoice = .automatic
    // Settings → Training → When you start.
    @AppStorage("settings.preferredWorkoutCapture") private var preferredRaw = WorkoutCapturePreference.automatic.rawValue
    @AppStorage("athlth.home.quickStart.watchConfigured") private var lastKnownWatchConfigured = false

    private var preferred: WorkoutCapturePreference {
        WorkoutCapturePreference(rawValue: preferredRaw) ?? .automatic
    }

    private var watchConfigured: Bool {
        ATHLTHHomeQuickCaptureChoice.configuredWatch(
            paired: watchPaired, installed: watchInstalled,
            previous: lastKnownWatchConfigured
        )
    }

    private var selectedDevice: ATHLTHHomeQuickCaptureChoice {
        let preference = loadedOwner == accountID ? capturePreference : .automatic
        return preference.displayedChoice(watchConfigured: watchConfigured, preferred: preferred)
    }

    private var selectedDeviceName: String {
        selectedDevice == .appleWatch ? "Apple Watch" : "iPhone"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text(ATHLTHLocalization.choose(english: "Train now", norwegian: "Tren nå"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                // Same 44-point height, slightly narrower beside the calendar.
                allModesButton
                devicePicker
            }

            let category = Category.freeTraining
            Button {
                launch(category, choice: selectedDevice)
            } label: {
                startWorkoutLabel
            }
            .buttonStyle(.plain)
            // Centres the button between the title row and the card's bottom.
            .padding(.top, -2)
            .contextMenu {
                Button {
                    launch(category, choice: .iPhone)
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Start on iPhone", norwegian: "Start på iPhone"), systemImage: "iphone")
                }
                .disabled(occupied)
                Button {
                    launch(category, choice: .appleWatch)
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Start on Apple Watch", norwegian: "Start på Apple Watch"), systemImage: "applewatch")
                }
                .disabled(occupied || !watchConfigured)
            }
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Starts an open workout. Hold to choose a device.",
                norwegian: "Starter en åpen økt. Hold inne for å velge enhet."
            ))
            .accessibilityValue(selectedDeviceName)
            .disabled(occupied)
            .accessibilityIdentifier("athlth-home-quick-start-freeTraining")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: Self.compactHeight, alignment: .topLeading)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .opacity(occupied ? 0.65 : 1)
        .onChange(of: watchConfigured, initial: true) { _, configured in
            if lastKnownWatchConfigured != configured { lastKnownWatchConfigured = configured }
        }
        .onChange(of: preferredRaw) { _, _ in
            capturePreference = .automatic
        }
        .task(id: "\(accountID.uuidString)|\(isActive)") {
            guard isActive else { return }
            if loadedOwner != accountID { capturePreference = .automatic }
            loadedOwner = accountID
        }
        .accessibilityIdentifier("athlth-home-quick-start-card")
    }

    private var allModesButton: some View {
        Button(action: onAll) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 38, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(occupied)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "All workout modes", norwegian: "Alle treningsmodus"))
        .accessibilityIdentifier("athlth-home-quick-start-all")
    }

    private var devicePicker: some View {
        Button {
            if loadedOwner != accountID {
                capturePreference = .automatic
                loadedOwner = accountID
            }
            capturePreference = capturePreference.toggled(watchConfigured: watchConfigured, preferred: preferred)
        } label: {
            Image(systemName: selectedDevice == .appleWatch ? "applewatch" : "iphone")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 38, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(occupied || !watchConfigured)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout device", norwegian: "Treningsenhet"))
        .accessibilityValue(selectedDeviceName)
        .accessibilityHint(watchConfigured
            ? ATHLTHLocalization.choose(english: "Switch between Apple Watch and iPhone", norwegian: "Bytt mellom Apple Watch og iPhone")
            : ATHLTHLocalization.choose(english: "No Apple Watch configured for recording", norwegian: "Ingen Apple Watch satt opp for treningsopptak"))
        .accessibilityIdentifier("athlth-home-quick-start-device")
    }

    private func launch(_ category: Category, choice: ATHLTHHomeQuickCaptureChoice) {
        guard !occupied,
              choice != .appleWatch || watchConfigured else { return }
        if loadedOwner != accountID { capturePreference = .automatic }
        ATHLTHQuickActivityUsage.record(category, for: accountID)
        loadedOwner = accountID
        onSelect(category, choice)
    }

    /// Keep the free-training entry as a single primary action, distinct
    /// from the two utility controls above it.
    private var startWorkoutLabel: some View {
        Text(ATHLTHLocalization.choose(english: "Start training", norwegian: "Start trening"))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 44.0 / 255, green: 64.0 / 255, blue: 84.0 / 255),
                        Color(red: 41.0 / 255, green: 59.0 / 255, blue: 78.0 / 255)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            // A compact visual button still provides a 44-point tap target.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 0 : 2)
    }
}
