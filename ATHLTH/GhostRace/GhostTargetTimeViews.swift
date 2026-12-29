import CoreLocation
import SwiftUI

enum GhostTargetTimeFormatter {
    static func parse(
        _ text: String
    ) -> TimeInterval? {
        let cleaned =
            text
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        guard !cleaned.isEmpty else {
            return nil
        }

        let parts =
            cleaned.split(
                separator: ":",
                omittingEmptySubsequences: false
            )

        guard (1...3).contains(parts.count),
              parts.allSatisfy({
                  Int($0) != nil
              })
        else {
            return nil
        }

        let values = parts.compactMap { Int($0) }
        guard values.count == parts.count,
              values.allSatisfy({ $0 >= 0 }) else { return nil }

        let total: Int
        switch values.count {
        case 1:
            guard values[0] <= 1_440 else { return nil }
            total = values[0] * 60
        case 2:
            guard values[0] <= 1_440,
                  values[1] < 60 else { return nil }
            total = values[0] * 60 + values[1]
        case 3:
            guard values[0] <= 24,
                  values[1] < 60,
                  values[2] < 60 else { return nil }
            total = values[0] * 3_600 + values[1] * 60 + values[2]
        default:
            return nil
        }

        // Both UI and engine use the same 1 minute - 24 hour range.
        guard (60...86_400).contains(total) else { return nil }
        return TimeInterval(total)
    }

    static func string(
        _ seconds: TimeInterval
    ) -> String {
        let total =
            max(
                Int(seconds.rounded()),
                0
            )
        let hours = total / 3_600
        let minutes =
            (total % 3_600) / 60
        let remainder =
            total % 60

        if hours > 0 {
            return String(
                format:
                    "%d:%02d:%02d",
                hours,
                minutes,
                remainder
            )
        }

        return String(
            format: "%d:%02d",
            minutes,
            remainder
        )
    }

    static func paceText(
        distanceKilometers: Double,
        duration: TimeInterval
    ) -> String {
        guard distanceKilometers > 0,
              duration > 0
        else {
            return "— /km"
        }

        let secondsPerKilometer =
            duration /
            distanceKilometers
        let total =
            max(
                Int(
                    secondsPerKilometer
                        .rounded()
                ),
                0
            )

        return String(
            format:
                "%d:%02d /km",
            total / 60,
            total % 60
        )
    }
}

enum GhostTargetGoalType: String, CaseIterable, Identifiable {
    case finishTime
    case pace

    var id: String { rawValue }
    var title: String {
        switch self {
        case .finishTime: return ATHLTHLocalization.choose(english: "Finish time", norwegian: "Sluttid")
        case .pace: return ATHLTHLocalization.choose(english: "Pace /km", norwegian: "Tempo per km")
        }
    }
}

enum GhostTargetPaceFormatter {
    static func secondsPerKilometer(from text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        // Whole minutes are valid: "5" means "5:00". Do not accept
        // incomplete colon input or out-of-range seconds.
        guard (1...2).contains(parts.count),
              let minutes = Int(parts[0]),
              (0...30).contains(minutes)
        else { return nil }
        let seconds: Int
        if parts.count == 2 {
            guard let parsed = Int(parts[1]), (0..<60).contains(parsed)
            else { return nil }
            seconds = parsed
        } else {
            seconds = 0
        }
        let value = Double(minutes * 60 + seconds)
        return (120...1_800).contains(value) ? value : nil
    }

    static func text(secondsPerKilometer seconds: TimeInterval) -> String {
        let value = max(Int(seconds.rounded()), 0)
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    static func duration(
        paceSeconds: TimeInterval,
        routeKilometers: Double
    ) -> TimeInterval? {
        guard paceSeconds.isFinite, (120...1_800).contains(paceSeconds),
              routeKilometers.isFinite, routeKilometers > 0 else { return nil }
        let duration = (paceSeconds * routeKilometers).rounded()
        return (60...86_400).contains(duration) ? duration : nil
    }
}

struct TargetGhostRoutePickerView: View {
    @EnvironmentObject private var session: AppSessionStore

    private var availableRoutes: [TrainingRoute] {
        session.libraryRoutes
            .filter { GhostTargetRouteEligibility.isUsable($0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        ATHLTHGhostRacePage(
            title: ATHLTHLocalization.choose(english: "Choose a route", norwegian: "Velg løype"),
            subtitle: ATHLTHLocalization.choose(
                english: "The ghost follows this course at your chosen finish time or pace.",
                norwegian: "Ghosten følger løypa i sluttiden eller farten du velger."),
            art: .route
        ) {
            LazyVStack(alignment: .leading, spacing: 12) {
                if availableRoutes.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(english: "No GPS routes yet", norwegian: "Ingen GPS-ruter ennå"),
                        systemImage: "map",
                        description: Text(ATHLTHLocalization.choose(
                            english: "Save a GPS route of at least 200 m to race a ghost on it.",
                            norwegian: "Lagre en GPS-rute på minst 200 meter for å løpe mot en ghost på den.")))
                } else {
                    ForEach(availableRoutes) { route in
                        NavigationLink {
                            TargetGhostSetupView(route: route)
                        } label: {
                            ATHLTHGhostRouteRow(route: route)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// Target Ghost needs real, continuous route geometry. Checking just a
// saved route's reported distance would offer races that cannot start.
enum GhostTargetRouteEligibility {
    /// The Target Ghost's clock uses the actual route polyline, never the
    /// potentially older/rounded distance displayed by a saved route.
    static func geometryDistanceKilometers(_ route: TrainingRoute) -> Double? {
        let coordinates = route.coordinates.sorted {
            $0.sequence < $1.sequence
        }
        guard coordinates.count >= 2 else { return nil }
        var previous: CLLocation?
        var totalMeters = 0.0
        for coordinate in coordinates {
            guard coordinate.latitude.isFinite,
                  coordinate.longitude.isFinite,
                  (-90...90).contains(coordinate.latitude),
                  (-180...180).contains(coordinate.longitude) else {
                return nil
            }
            let location = CLLocation(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            if let previous {
                let increment = location.distance(from: previous)
                guard increment.isFinite, increment >= 0 else { return nil }
                totalMeters += increment
            }
            previous = location
        }
        guard totalMeters.isFinite, totalMeters >= 200 else { return nil }
        return totalMeters / 1_000
    }

    static func isUsable(_ route: TrainingRoute) -> Bool {
        geometryDistanceKilometers(route) != nil
    }
}

private struct GhostQuickTargetOption: Identifiable {
    let id: String
    let title: String
    let icon: String
    let duration: TimeInterval
}

private struct GhostTargetSuggestion: Identifiable {
    let id: String
    let title: String
    let detail: String
    let duration: TimeInterval
    let icon: String
}

struct TargetGhostSetupView: View {
    @Environment(\.dismiss)
    private var dismiss

    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var settings:
        AppSettingsStore
    @EnvironmentObject private var watchConnection:
        AppleWatchConnectionStore
    @EnvironmentObject private var phoneWorkout:
        IPhoneWorkoutStore
    @EnvironmentObject private var ghostRace:
        GhostRaceStore
    @EnvironmentObject private var realtime:
        ATHLTHRealtimeSocialStore
    @EnvironmentObject private var health:
        HealthKitManager

    @StateObject private var routeAttempts =
        RouteAttemptStore()
    @StateObject private var publicTrailAttempts =
        PublicTrailAttemptStore()

    let route: TrainingRoute
    var challengeTitle: String? = nil
    private let suggestedBaselineDuration: TimeInterval
    private let routeReady: Bool

    private var routeGeometryKilometers: Double {
        GhostTargetRouteEligibility.geometryDistanceKilometers(route) ?? 0
    }

    @State private var targetTimeText: String
    @State private var targetPaceText: String
    @FocusState private var paceFieldFocused: Bool
    @State private var goalType: GhostTargetGoalType = .finishTime
    @State private var pacingStrategy: GhostTargetPacingStrategy = .even
    @State private var warmup = ATHLTHRouteWarmupConfiguration.disabled
    @StateObject private var countdown = ATHLTHGhostCountdownController()
    @AppStorage("athlth.ghostRace.target.advancedMode")
    private var advancedMode = false
    @State private var confirmingStart = false
    @State private var templateName = ""
    @State private var namingRouteTemplate = false
    @State private var routeTemplateSaved = false
    private let preferredStrategy: GhostTargetPacingStrategy?
    @State private var starting = false
    @State private var loadingHistory = false
    @State private var errorMessage: String?
    @State private var captureDevice:
        WorkoutCaptureDevice = .iPhone

    init(
        route: TrainingRoute,
        challengeTitle: String? = nil,
        suggestedDurationSeconds: TimeInterval? = nil,
        preferredStrategy: GhostTargetPacingStrategy? = nil
    ) {
        self.preferredStrategy = preferredStrategy
        self.route = route
        self.challengeTitle = challengeTitle
        let routeGeometryKilometers =
            GhostTargetRouteEligibility.geometryDistanceKilometers(route) ?? 0

        // Arena can prefill a rival's voluntarily shared time. The user
        // may edit the target before starting; no opponent GPS is replayed.
        let sharedTime = suggestedDurationSeconds.flatMap { seconds -> Double? in
            seconds.isFinite && (60...86_400).contains(seconds) ? seconds : nil
        }
        let distanceBasedSuggestion: TimeInterval =
            routeGeometryKilometers.isFinite &&
            routeGeometryKilometers > 0
            ? min(max(routeGeometryKilometers * 330, 300), 86_400)
            : 1_800
        let rawSuggestion = sharedTime ??
            route.expectedTravelTimeSeconds ??
            distanceBasedSuggestion
        let suggested = rawSuggestion.isFinite
            ? min(max(rawSuggestion.rounded(), 60), 86_400)
            : distanceBasedSuggestion

        self.suggestedBaselineDuration = suggested
        self.routeReady = GhostTargetRouteEligibility.isUsable(route)
        _targetTimeText = State(
            initialValue: GhostTargetTimeFormatter.string(suggested)
        )
        _targetPaceText = State(
            initialValue: GhostTargetPaceFormatter.text(
                secondsPerKilometer: suggested / max(routeGeometryKilometers, 0.1)
            )
        )
    }

    private var isPublicTrail: Bool {
        route.routeSource == "openstreetmap" ||
        route.ownerID ==
            PublicTrailRecord.publicSourceOwnerID ||
        route.sharedSourceOwnerID ==
            PublicTrailRecord.publicSourceOwnerID
    }

    private var publicTrailID: UUID {
        route.sharedSourceRouteID ?? route.id
    }

    private var targetDuration: TimeInterval? {
        switch goalType {
        case .finishTime:
            return GhostTargetTimeFormatter.parse(targetTimeText)
        case .pace:
            guard let pace = GhostTargetPaceFormatter
                .secondsPerKilometer(from: targetPaceText) else { return nil }
            return GhostTargetPaceFormatter.duration(
                paceSeconds: pace,
                routeKilometers: routeGeometryKilometers
            )
        }
    }

    private var basicTargetOptions: [GhostQuickTargetOption] {
        [
            GhostQuickTargetOption(
                id: "relaxed",
                title: ATHLTHLocalization.choose(
                    english: "More time", norwegian: "Mer tid"
                ),
                icon: "tortoise",
                duration: min(86_400, (suggestedBaselineDuration * 1.10).rounded())
            ),
            GhostQuickTargetOption(
                id: "suggested",
                title: ATHLTHLocalization.choose(
                    english: "Suggested", norwegian: "Forslag"
                ),
                icon: "checkmark.circle",
                duration: suggestedBaselineDuration
            ),
            GhostQuickTargetOption(
                id: "ambitious",
                title: ATHLTHLocalization.choose(
                    english: "Less time", norwegian: "Mindre tid"
                ),
                icon: "bolt",
                duration: max(60, (suggestedBaselineDuration * 0.90).rounded())
            )
        ]
    }

    private var historicalAttempts:
        [RouteAttemptRecord] {
        if isPublicTrail {
            return publicTrailAttempts
                .attempts(
                    for: session.profile.userID
                )
        }

        return routeAttempts
            .attempts(
                for: session.profile.userID
            )
    }

    private var qualifyingAttempts:
        [RouteAttemptRecord] {
        historicalAttempts
            .filter(\.leaderboardEligible)
    }

    private var personalBest:
        RouteAttemptRecord? {
        qualifyingAttempts.min {
            $0.durationSeconds <
                $1.durationSeconds
        }
    }

    private var latestAttempt:
        RouteAttemptRecord? {
        historicalAttempts.max {
            $0.startedAt <
                $1.startedAt
        }
    }

    private var historyError: String? {
        isPublicTrail
            ? publicTrailAttempts.errorMessage
            : routeAttempts.errorMessage
    }

    private var smartTargets:
        [GhostTargetSuggestion] {
        var suggestions:
            [GhostTargetSuggestion] = []

        func add(
            id: String,
            title: String,
            detail: String,
            duration: TimeInterval,
            icon: String
        ) {
            let safeDuration =
                max(duration.rounded(), 60)

            guard !suggestions.contains(
                where: {
                    abs(
                        $0.duration -
                        safeDuration
                    ) < 0.5
                }
            )
            else {
                return
            }

            suggestions.append(
                GhostTargetSuggestion(
                    id: id,
                    title: title,
                    detail: detail,
                    duration: safeDuration,
                    icon: icon
                )
            )
        }

        if let personalBest {
            let best =
                personalBest.durationSeconds

            add(
                id: "match-pb",
                title: ATHLTHLocalization.choose(english: "Match PB", norwegian: "Lik persen"),
                detail:
                    GhostTargetTimeFormatter
                        .string(best),
                duration: best,
                icon: "medal.fill"
            )

            add(
                id: "pb-15",
                title: "PB − 15 sec",
                detail:
                    GhostTargetTimeFormatter
                        .string(best - 15),
                duration: best - 15,
                icon: "bolt.fill"
            )

            add(
                id: "pb-30",
                title: "PB − 30 sec",
                detail:
                    GhostTargetTimeFormatter
                        .string(best - 30),
                duration: best - 30,
                icon: "bolt.circle.fill"
            )

            for percent in [1.0, 2.0, 5.0] {
                let multiplier =
                    1 - percent / 100
                let duration =
                    best * multiplier

                add(
                    id:
                        "pb-\(Int(percent))-percent",
                    title:
                        "\(Int(percent))% faster",
                    detail:
                        GhostTargetTimeFormatter
                            .string(duration),
                    duration: duration,
                    icon:
                        percent >= 5
                            ? "flame.fill"
                            : "speedometer"
                )
            }
        }

        if let latestAttempt {
            let latest =
                latestAttempt.durationSeconds

            add(
                id: "latest-match",
                title: ATHLTHLocalization.choose(english: "Match last run", norwegian: "Lik forrige tur"),
                detail:
                    GhostTargetTimeFormatter
                        .string(latest),
                duration: latest,
                icon: "clock.arrow.circlepath"
            )

            add(
                id: "latest-30",
                title: ATHLTHLocalization.choose(english: "Last run − 30 sec", norwegian: "Forrige tur − 30 sek"),
                detail:
                    GhostTargetTimeFormatter
                        .string(latest - 30),
                duration: latest - 30,
                icon: "arrow.up.right"
            )

            add(
                id: "latest-60",
                title: ATHLTHLocalization.choose(english: "Last run − 1 min", norwegian: "Forrige tur − 1 min"),
                detail:
                    GhostTargetTimeFormatter
                        .string(latest - 60),
                duration: latest - 60,
                icon: "arrow.up.right.circle.fill"
            )
        }

        return suggestions
    }

    private var canStart: Bool {
        guard let targetDuration,
              (60...86_400).contains(targetDuration),
              routeReady,
              !starting
        else {
            return false
        }

        switch captureDevice {
        case .iPhone:
            return phoneWorkout.active == nil
        case .appleWatch:
            return watchConnection.isReady &&
                !watchConnection
                    .workoutLaunchInProgress
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var iPhoneSubtitle: String {
        phoneWorkout.active == nil
            ? tr("Record with iPhone GPS and see the ghost live.", "Registrer med GPS på iPhone og se ghosten direkte.")
            : tr("Finish the active iPhone workout before starting.", "Fullfør den aktive iPhone-økten før du starter.")
    }

    private var paceDescription: String {
        guard let targetDuration else { return "—" }
        return GhostTargetTimeFormatter.paceText(distanceKilometers: routeGeometryKilometers, duration: targetDuration)
    }

    private var targetMetrics: [ATHLTHGhostMetric] {
        [.init(title: tr("Route", "Rute"), value: ATHLTHMetricText.kilometers(routeGeometryKilometers)),
         .init(title: tr("Average pace", "Snittfart"), value: paceDescription),
         .init(title: tr("Finish time", "Sluttid"), value: targetDuration.map(GhostTargetTimeFormatter.string) ?? "—")]
    }

    private func adjustTarget(_ seconds: TimeInterval) {
        setTarget(min(max((targetDuration ?? suggestedBaselineDuration) + seconds, 60), 86_400))
    }

    var body: some View {
        ATHLTHGhostRacePage(
            title: tr("Set your goal. Chase it.", "Sett et mål og jag det."),
            subtitle: challengeTitle ?? route.title,
            art: .route
        ) {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    summaryCard
                    experienceSelector
                }
                startNotice
                if advancedMode {
                    targetChoiceCard
                    ghostStrategyCard
                    splitPreviewCard
                    if personalBest != nil || latestAttempt != nil || loadingHistory {
                        historyCard
                    }
                } else {
                    basicTargetCard
                    ghostStrategyCard
                }
                ATHLTHGhostSetupCard(
                    warmup: $warmup, device: $captureDevice,
                    watchConnected: watchConnection.isReady && !watchConnection.workoutLaunchInProgress,
                    iPhoneEnabled: phoneWorkout.active == nil,
                    iPhoneSubtitle: iPhoneSubtitle)
                if session.signedIn { templateButton }
            }
        } action: {
            ATHLTHGhostActionBar(
                summary: targetDuration.map(GhostTargetTimeFormatter.string) ?? "—",
                detail: ATHLTHMetricText.kilometers(routeGeometryKilometers) + " · " + paceDescription,
                title: "Start", busy: starting, enabled: canStart
            ) {
                confirmingStart = true
            }
        }
        .onChange(of: advancedMode) { _, isAdvanced in
            if !isAdvanced {
                // Pacing and device are visible in both modes, so keep them.
                if let duration = targetDuration {
                    setTarget(duration)
                }
            } else {
                Task { await loadAttemptHistory() }
            }
        }
        .onAppear {
            if let preferredStrategy {
                pacingStrategy = preferredStrategy
            }
        }
        .athlthGhostCountdown(countdown)
        .alert(tr("Save route template", "Lagre rutemal"), isPresented: $namingRouteTemplate) {
            TextField(tr("Template name", "Navn på mal"), text: $templateName)
            Button(tr("Save", "Lagre")) { saveRouteTemplate() }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: { Text(tr("Saves the route, direction, finish time and pacing.", "Lagrer rute, retning, sluttid og fartsplan.")) }
        .task(id: route.id) {
            // Personal route history is an advanced insight; Basic should
            // not wait for HealthKit queries to display its starting goal.
            if advancedMode {
                await loadAttemptHistory()
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Ready to chase your goal?",
                norwegian: "Klar til å jage målet?"
            ),
            isPresented: $confirmingStart,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Start Ghost Race",
                norwegian: "Start Ghost Race"
            )) {
                Task { await start() }
            }
        } message: {
            let device = captureDevice == .iPhone ? "iPhone" : "Apple Watch"
            Text("\(route.title) · \(targetDuration.map(GhostTargetTimeFormatter.string) ?? "—") · \(pacingStrategy.title) · \(device)")
        }
        .alert(
            "Ghost Race",
            isPresented: Binding(
                get: {
                    errorMessage != nil
                },
                set: { visible in
                    if !visible {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button(
                "OK",
                role: .cancel
            ) {}
        } message: {
            Text(
                errorMessage ?? ""
            )
        }
    }

    @ViewBuilder
    private var startNotice: some View {
        if !routeReady {
            Label(tr("This route cannot be used as a ghost. Choose another saved GPS route.",
                     "Denne løypa kan ikke brukes som ghost. Velg en annen lagret GPS-løype."),
                  systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.primaryText)
        } else if phoneWorkout.active != nil {
            Label(tr("Finish the active workout before starting a new Ghost Race.",
                     "Avslutt den aktive økten før du starter et nytt Ghost Race."),
                  systemImage: "info.circle")
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    @ViewBuilder
    private var templateButton: some View {
        let savedRoute = ATHLTHRouteGhostTemplate.matchingLibraryRoute(route, in: session.libraryRoutes)
        VStack(spacing: 4) {
            Button {
                templateName = route.title
                namingRouteTemplate = true
            } label: {
                Label(routeTemplateSaved ? tr("Template saved", "Mal lagret") : tr("Save as route template", "Lagre som rutemal"),
                      systemImage: routeTemplateSaved ? "checkmark" : "bookmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!routeReady || targetDuration == nil || savedRoute == nil)
            .opacity(savedRoute == nil ? 0.4 : 1)
            if savedRoute == nil {
                Text(tr("Save the route in your library to make a template of it.",
                        "Lagre ruten i biblioteket for å lage en mal av den."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var experienceSelector: some View {
        HStack(spacing: 8) {
            Text(ATHLTHLocalization.choose(
                english: "Display", norwegian: "Visning"
            ))
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHTheme.mutedText)

            Spacer(minLength: 8)

            HStack(spacing: 3) {
                experienceChoice(
                    title: ATHLTHLocalization.choose(
                        english: "Basic", norwegian: "Enkel"
                    ),
                    isAdvanced: false
                )
                experienceChoice(
                    title: ATHLTHLocalization.choose(
                        english: "Advanced", norwegian: "Avansert"
                    ),
                    isAdvanced: true
                )
            }
            .padding(3)
            .background(ATHLTHTheme.surfaceStone, in: Capsule())
        }
        .padding(.horizontal, 3)
    }

    private func experienceChoice(
        title: String,
        isAdvanced: Bool
    ) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                advancedMode = isAdvanced
            }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    advancedMode == isAdvanced
                        ? ATHLTHTheme.primaryText
                        : ATHLTHTheme.mutedText
                )
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(
                    advancedMode == isAdvanced ? ATHLTHTheme.card : Color.clear,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(advancedMode == isAdvanced ? .isSelected : [])
    }

    private var basicTargetCard: some View {
        ATHLTHGhostTargetPanel(title: tr("The time you want to beat", "Tiden du vil slå"), metrics: targetMetrics) {
            ATHLTHGhostDial(text: $targetTimeText, placeholder: "45:00", unit: tr("finish time", "sluttid"),
                            accessibilityTitle: tr("Finish time", "Sluttid"),
                            slower: { adjustTarget(15) }, faster: { adjustTarget(-15) })
            if targetDuration == nil {
                Text(tr("Use MM:SS or H:MM:SS (1 min–24 h).", "Bruk MM:SS eller T:MM:SS (1 min–24 t)."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHGhostPalette.gold)
            }
            HStack(spacing: 8) {
                ForEach(basicTargetOptions) { option in
                    ATHLTHGhostChip(
                        title: GhostTargetTimeFormatter.string(option.duration), detail: option.title,
                        selected: targetDuration.map { abs($0 - option.duration) < 0.5 } ?? false,
                        onNight: true
                    ) {
                        setTarget(option.duration)
                    }
                }
            }
            Text(tr("The suggestion comes from the course, not from your fitness.",
                    "Forslaget er basert på løypa, ikke på formen din."))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    /// The preview uses the same terrain integration as the race engine,
    /// instead of incorrectly showing an even 50/50 split on hilly routes.
    private var terrainHalfwayTimeFraction: Double {
        let coordinates = route.coordinates.sorted { $0.sequence < $1.sequence }
        guard coordinates.count >= 2 else { return 0.5 }
        var cumulative = [Double](repeating: 0, count: coordinates.count)
        for i in 1..<coordinates.count {
            let a = CLLocation(
                latitude: coordinates[i - 1].latitude,
                longitude: coordinates[i - 1].longitude
            )
            let b = CLLocation(
                latitude: coordinates[i].latitude,
                longitude: coordinates[i].longitude
            )
            cumulative[i] = cumulative[i - 1] + a.distance(from: b)
        }
        guard let total = cumulative.last, total > 0 else { return 0.5 }
        let fractions = GhostTargetPacingStrategy.terrainElapsedFractions(
            coordinates: coordinates, cumulativeMeters: cumulative
        )
        let half = total / 2
        guard let upper = cumulative.firstIndex(where: { $0 >= half }),
              upper > 0 else { return 0.5 }
        let lower = upper - 1
        let span = cumulative[upper] - cumulative[lower]
        guard span > 0 else { return fractions[upper] }
        let ratio = (half - cumulative[lower]) / span
        return fractions[lower] + ratio *
            (fractions[upper] - fractions[lower])
    }

    private var splitPreviewCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 13) {
                Text(ATHLTHLocalization.choose(
                    english: "Ghost pacing preview",
                    norwegian: "Slik disponerer Ghosten løpet"
                ))
                .font(ATHLTHTrainDesign.cardTitle)

                Text(ATHLTHLocalization.choose(
                    english: "Estimated split times derived from your target and selected strategy.",
                    norwegian: "Beregnet splittid basert på målet og valgt strategi."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)

                if let targetDuration {
                    let halfway = targetDuration *
                        (pacingStrategy == .terrainAdaptive
                            ? terrainHalfwayTimeFraction
                            : pacingStrategy.elapsedFraction(at: 0.5))

                    HStack(spacing: 10) {
                        splitPreviewHalf(
                            title: ATHLTHLocalization.choose(
                                english: "First half", norwegian: "Første halvdel"
                            ),
                            seconds: halfway,
                            icon: "1.circle"
                        )
                        splitPreviewHalf(
                            title: ATHLTHLocalization.choose(
                                english: "Second half", norwegian: "Andre halvdel"
                            ),
                            seconds: targetDuration - halfway,
                            icon: "2.circle"
                        )
                    }

                    Label(
                        pacingStrategy.title,
                        systemImage: pacingStrategy.icon
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "Enter a valid goal to preview your splits.",
                        norwegian: "Legg inn et gyldig mål for å se splittene."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
        }
    }

    private func splitPreviewHalf(
        title: String, seconds: TimeInterval, icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(2)
            Text(GhostTargetTimeFormatter.string(seconds))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(ATHLTHTheme.surfaceStone,
                    in: RoundedRectangle(cornerRadius: 15))
    }

    private var summaryCard: some View {
        ATHLTHUnifiedCard(compact: true) {
            HStack(spacing: 14) {
                RouteMapSnapshotThumbnail(route: route, height: 88)
                    .frame(width: 108, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(route.title)
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                    Text([ATHLTHMetricText.kilometers(routeGeometryKilometers),
                          RouteCardPresentation.climb(route.elevationGainMeters)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                Spacer(minLength: 0)
                if loadingHistory { ProgressView().controlSize(.small) }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var targetChoiceCard: some View {
        ATHLTHUnifiedCard {
            VStack(
                alignment: .leading,
                spacing: 16
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 4
                ) {
                    Text(ATHLTHLocalization.choose(
                        english: "Choose your target", norwegian: "Velg målet ditt"
                    ))
                        .font(ATHLTHTrainDesign.cardTitle)

                    Text(
                        smartTargets.isEmpty
                            ? ATHLTHLocalization.choose(
                                english: "Choose your finish time or switch to a pace target. Matched runs can provide personal suggestions later.",
                                norwegian: "Velg sluttid eller tempomål. Tidligere løp på samme rute kan senere gi personlige forslag."
                            )
                            : ATHLTHLocalization.choose(
                                english: "Choose a personal suggestion or enter an exact goal.",
                                norwegian: "Velg et personlig forslag eller angi et nøyaktig mål."
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if !smartTargets.isEmpty {
                    ScrollView(
                        .horizontal,
                        showsIndicators: false
                    ) {
                        HStack(spacing: 10) {
                            ForEach(
                                Array(smartTargets.prefix(
                                    advancedMode ? smartTargets.count : 2
                                ))
                            ) { suggestion in
                                targetSuggestion(
                                    suggestion
                                )
                            }
                        }
                    }
                }

                if advancedMode {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Goal type", norwegian: "Måltype"
                        ),
                        selection: $goalType
                    ) {
                        ForEach(GhostTargetGoalType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if advancedMode && goalType == .pace {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(ATHLTHLocalization.choose(
                            english: "Desired pace", norwegian: "Ønsket tempo"
                        ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        HStack(spacing: 12) {
                            paceStepButton(-5)
                            TextField("5:00", text: $targetPaceText)
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .keyboardType(.numbersAndPunctuation)
                                .focused($paceFieldFocused)
                                .onSubmit { finalizePaceEntry() }
                                .onChange(of: paceFieldFocused) { _, focused in
                                    if !focused { finalizePaceEntry() }
                                }
                                .multilineTextAlignment(.center)
                                .monospacedDigit()
                                .padding(12)
                                .background(ATHLTHTheme.surfaceSage,
                                            in: RoundedRectangle(cornerRadius: 16))
                            Text("/km")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            paceStepButton(5)
                        }
                        Text(ATHLTHLocalization.choose(
                            english: "The finish time updates automatically from the course length.",
                            norwegian: "Sluttiden beregnes automatisk ut fra rutelengden."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                } else {
                VStack(
                    alignment: .leading,
                    spacing: 9
                ) {
                    Text(ATHLTHLocalization.choose(
                        english: "Exact finish time",
                        norwegian: "Ønsket sluttid"
                    ))
                        .font(
                            .caption
                                .weight(.semibold)
                        )
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )

                    TextField(
                        "45:00",
                        text:
                            $targetTimeText
                    )
                    .font(
                        .system(
                            size: 36,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .keyboardType(
                        .numbersAndPunctuation
                    )
                    .textInputAutocapitalization(
                        .never
                    )
                    .autocorrectionDisabled()
                    .padding(14)
                    .background(
                        ATHLTHTheme
                            .surfaceSage,
                        in:
                            RoundedRectangle(
                                cornerRadius: 16,
                                style: .continuous
                            )
                    )

                    Text(ATHLTHLocalization.choose(
                        english: "Use MM:SS or H:MM:SS.",
                        norwegian: "Bruk MM:SS eller T:MM:SS."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                if advancedMode {
                    quickAdjuster
                }
                }

                if let duration = targetDuration {
                    Label(
                        ATHLTHLocalization.format(
                            english: "Estimated finish: %@",
                            norwegian: "Beregnet sluttid: %@",
                            GhostTargetTimeFormatter.string(duration)
                        ),
                        systemImage: "flag.checkered"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                }

                if let targetDuration {
                    HStack {
                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            Text(ATHLTHLocalization.choose(
                                english: "Required average pace",
                                norwegian: "Nødvendig gjennomsnittstempo"
                            ))
                                .font(.caption)
                                .foregroundStyle(
                                    .secondary
                                )

                            Text(
                                GhostTargetTimeFormatter
                                    .paceText(
                                        distanceKilometers:
                                            routeGeometryKilometers,
                                        duration:
                                            targetDuration
                                    )
                            )
                            .font(
                                .title3
                                    .weight(.bold)
                            )
                            .monospacedDigit()
                        }

                        Spacer()

                        Image(
                            systemName:
                                "figure.run"
                        )
                        .font(.title2)
                        .foregroundStyle(
                            ATHLTHTheme.vitality
                        )
                    }
                }
            }
        }
    }

    private func finalizePaceEntry() {
        guard let seconds = GhostTargetPaceFormatter.secondsPerKilometer(
            from: targetPaceText
        ) else { return }
        targetPaceText = GhostTargetPaceFormatter.text(
            secondsPerKilometer: seconds
        )
    }

    private func paceStepButton(_ step: Int) -> some View {
        Button {
            let current = GhostTargetPaceFormatter.secondsPerKilometer(
                from: targetPaceText
            ) ?? 300
            let next = min(max(current + Double(step), 120), 1_800)
            targetPaceText = GhostTargetPaceFormatter.text(
                secondsPerKilometer: next
            )
        } label: {
            Image(systemName: step < 0 ? "minus" : "plus")
                .font(.system(size: 14, weight: .bold))
                .frame(width: 44, height: 44)
                .background(ATHLTHTheme.surfaceStone, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(step < 0 ? ATHLTHLocalization.choose(english: "Slower pace", norwegian: "Reduser tempo") : ATHLTHLocalization.choose(english: "Faster pace", norwegian: "Øk tempo"))
    }

    private var ghostStrategyCard: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(ATHLTHLocalization.choose(
                    english: "The ghost's pacing",
                    norwegian: "Ghostens fartsplan"
                ))
                .font(ATHLTHTrainDesign.cardTitle)
                Text(ATHLTHLocalization.choose(
                    english: "Choose how your ghost spreads its pace over the route.",
                    norwegian: "Velg hvordan Ghosten fordeler tempoet gjennom løypa."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8),
                              GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(GhostTargetPacingStrategy.allCases) { strategy in
                        Button {
                            pacingStrategy = strategy
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: strategy.icon)
                                    Spacer(minLength: 2)
                                    if pacingStrategy == strategy {
                                        Image(systemName: "checkmark.circle.fill")
                                    }
                                }
                                .font(.system(size: 14, weight: .semibold))
                                Text(strategy.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(strategy.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
                            .padding(10)
                            .background(
                                pacingStrategy == strategy
                                    ? ATHLTHTheme.accentSoft
                                    : ATHLTHTheme.surfaceStone,
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(
                                        pacingStrategy == strategy
                                            ? ATHLTHTheme.accentDeep : ATHLTHTheme.border,
                                        lineWidth: pacingStrategy == strategy ? 1.4 : 0.6
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var quickAdjuster: some View {
        VStack(
            alignment: .leading,
            spacing: 8
        ) {
            Text(ATHLTHLocalization.choose(
                english: "Fine tune",
                norwegian: "Finjuster"
            ))
                .font(
                    .caption
                        .weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

            ScrollView(
                .horizontal,
                showsIndicators: false
            ) {
                HStack(spacing: 8) {
                    adjustmentButton(
                        "− 1 min",
                        seconds: -60
                    )
                    adjustmentButton(
                        "− 30 " + tr("sec", "sek"),
                        seconds: -30
                    )
                    adjustmentButton(
                        "− 15 " + tr("sec", "sek"),
                        seconds: -15
                    )
                    adjustmentButton(
                        "− 5 " + tr("sec", "sek"),
                        seconds: -5
                    )
                    adjustmentButton(
                        "+ 15 " + tr("sec", "sek"),
                        seconds: 15
                    )
                    adjustmentButton(
                        "+ 30 " + tr("sec", "sek"),
                        seconds: 30
                    )
                }
            }
        }
    }

    private var historyCard: some View {
        ATHLTHUnifiedCard {
            VStack(
                alignment: .leading,
                spacing: 12
            ) {
                HStack {
                    VStack(
                        alignment: .leading,
                        spacing: 3
                    ) {
                        Text(tr("Your history", "Din historikk"))
                            .font(ATHLTHTrainDesign.cardTitle)

                        Text(
                            tr("Matched runs on this course", "Godkjente løp i denne løypa")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if loadingHistory {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let personalBest {
                    historyRow(
                        title: tr("Personal best", "Personlig rekord"),
                        value:
                            GhostTargetTimeFormatter
                                .string(
                                    personalBest
                                        .durationSeconds
                                ),
                        detail:
                            String(
                                format:
                                    ATHLTHLocalization.choose(english: "%.0f%% route match", norwegian: "%.0f %% rutetreff"),
                                personalBest
                                    .routeMatchPercent
                            ),
                        icon: "medal.fill"
                    )
                }

                if let latestAttempt {
                    if personalBest?.id !=
                        latestAttempt.id {
                        Divider()

                        historyRow(
                            title: ATHLTHLocalization.choose(english: "Last run", norwegian: "Forrige tur"),
                            value:
                                GhostTargetTimeFormatter
                                    .string(
                                        latestAttempt
                                            .durationSeconds
                                    ),
                            detail:
                                latestAttempt
                                    .startedAt
                                    .formatted(
                                        date:
                                            .abbreviated,
                                        time:
                                            .omitted
                                    ),
                            icon:
                                "clock.arrow.circlepath"
                        )
                    }
                }

                if personalBest == nil &&
                    latestAttempt == nil &&
                    !loadingHistory {
                    Text(
                        historyError ??
                        ATHLTHLocalization.choose(english: "No matched attempts on this route yet.", norwegian: "Ingen forsøk på denne ruten ennå.")
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func targetSuggestion(
        _ suggestion:
            GhostTargetSuggestion
    ) -> some View {
        let selected =
            targetDuration.map {
                abs(
                    $0 -
                    suggestion.duration
                ) < 0.5
            } ?? false

        return Button {
            setTarget(
                suggestion.duration
            )
        } label: {
            VStack(
                alignment: .leading,
                spacing: 7
            ) {
                Image(
                    systemName:
                        suggestion.icon
                )
                .font(.headline)

                Text(
                    suggestion.title
                )
                .font(
                    .caption
                        .weight(.semibold)
                )

                Text(
                    suggestion.detail
                )
                .font(
                    .caption2
                        .monospacedDigit()
                )
                .foregroundStyle(
                    selected
                        ? Color.white
                            .opacity(0.78)
                        : ATHLTHTheme
                            .mutedText
                )
            }
            .foregroundStyle(
                selected
                    ? Color.white
                    : ATHLTHTheme
                        .primaryText
            )
            .frame(
                width: 126,
                alignment: .leading
            )
            .padding(12)
            .background(
                selected
                    ? ATHLTHTheme
                        .vitality
                    : ATHLTHTheme
                        .surfaceStone,
                in:
                    RoundedRectangle(
                        cornerRadius: 16,
                        style: .continuous
                    )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
                .stroke(
                    selected
                        ? Color.clear
                        : ATHLTHTheme.border,
                    lineWidth: 0.8
                )
            }
        }
        .buttonStyle(.plain)
    }

    private func adjustmentButton(
        _ title: String,
        seconds: TimeInterval
    ) -> some View {
        Button {
            let base =
                targetDuration ??
                route.expectedTravelTimeSeconds ??
                max(
                    routeGeometryKilometers *
                        330,
                    5 * 60
                )

            setTarget(
                max(
                    base + seconds,
                    60
                )
            )
        } label: {
            Text(title)
                .font(
                    .caption
                        .weight(.semibold)
                )
                .foregroundStyle(
                    seconds < 0
                        ? ATHLTHTheme
                            .vitality
                        : ATHLTHTheme
                            .primaryText
                )
                .padding(
                    .horizontal,
                    11
                )
                .frame(minHeight: 44)
                .background(
                    ATHLTHTheme
                        .surfaceStone,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .stroke(
                            ATHLTHTheme.border,
                            lineWidth: 0.8
                        )
                }
        }
        .buttonStyle(.plain)
    }

    private func historyRow(
        title: String,
        value: String,
        detail: String,
        icon: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(
                systemName: icon
            )
            .font(.headline)
            .foregroundStyle(
                ATHLTHTheme.vitality
            )
            .frame(
                width: 38,
                height: 38
            )
            .background(
                ATHLTHTheme
                    .vitalitySoft,
                in:
                    RoundedRectangle(
                        cornerRadius: 12,
                        style: .continuous
                    )
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(title)
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )

                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(
                        .secondary
                    )
            }

            Spacer()

            Text(value)
                .font(
                    .headline
                        .monospacedDigit()
                )
        }
    }

    private func setTarget(
        _ duration: TimeInterval
    ) {
        targetTimeText = GhostTargetTimeFormatter.string(duration)
        let pace = duration / max(routeGeometryKilometers, 0.1)
        targetPaceText = GhostTargetPaceFormatter.text(
            secondsPerKilometer: pace
        )
        goalType = .finishTime
    }

    @MainActor
    private func loadAttemptHistory()
        async
    {
        loadingHistory = true
        defer {
            loadingHistory = false
        }

        if isPublicTrail {
            if health
                .hasRequestedAuthorization {
                await publicTrailAttempts
                    .syncHealthAttempts(
                        for: route,
                        trailID:
                            publicTrailID,
                        userID:
                            session
                                .profile
                                .userID,
                        health: health
                    )
            } else {
                await publicTrailAttempts
                    .refresh(
                        trailID:
                            publicTrailID
                    )
            }

            return
        }

        if health.hasRequestedAuthorization {
            await routeAttempts
                .syncHealthAttempts(
                    for: route,
                    userID:
                        session
                            .profile
                            .userID,
                    health: health
                )
        } else {
            await routeAttempts.refresh(
                routeID: route.id
            )
        }
    }

    private func saveRouteTemplate() {
        guard session.signedIn, let duration = targetDuration,
              (60...86_400).contains(duration),
              let link = ATHLTHRouteGhostTemplate.matchingLibraryRoute(route, in: session.libraryRoutes) else { return }
        let name = String(templateName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty else { return }
        ATHLTHRouteGhostTemplateStore.save(
            .init(id: UUID(), name: name, routeID: link.id, reversed: link.reversed,
                  durationSeconds: duration, strategy: pacingStrategy),
            userID: session.profile.userID)
        routeTemplateSaved = true
    }

    @MainActor
    private func start() async {
        guard routeReady,
              let targetDuration,
              (60...86_400).contains(targetDuration) else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Choose a valid finish time and a GPS route.",
                norwegian: "Velg en gyldig sluttid og en GPS-løype."
            )
            return
        }

        starting = true
        defer {
            starting = false
        }

        do {
            guard await countdown.run(skipping: warmup.enabled) else { return }
            realtime.selectLiveGhost(nil)

            try await GhostRaceStartService
                .startTarget(
                    route: route,
                    targetDurationSeconds: targetDuration,
                    strategy: pacingStrategy,
                    ownerID:
                        session.profile.userID,
                    ghostRace:
                        ghostRace,
                    watchConnection:
                        watchConnection,
                    phoneWorkout:
                        phoneWorkout,
                    captureDevice: captureDevice,
                    settings: settings,
                    maximumHeartRateBPM: ATHLTHHeartRateZones.resolvedMaximumBPM(
                        configured: session.onboardingProfile?.maximumHeartRateBPM,
                        dateOfBirth: session.onboardingProfile?.dateOfBirth
                    ),
                    warmup: warmup
                )

            dismiss()
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }
}
