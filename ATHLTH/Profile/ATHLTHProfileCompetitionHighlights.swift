import Foundation
import SwiftUI

/// Account-scoped profile highlights. Counts reflect completed activity,
/// never planned sessions or a guessed global leaderboard.
enum ATHLTHProfileHighlights {
    enum ActivityKind: String, CaseIterable, Identifiable {
        case all, exercise, interval, route

        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return ATHLTHLocalization.choose(english: "All", norwegian: "Alle")
            case .exercise: return ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
            case .interval: return ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervaller")
            case .route: return ATHLTHLocalization.choose(english: "Routes", norwegian: "Ruter")
            }
        }
        var icon: String {
            switch self {
            case .all: return "square.grid.2x2"
            case .exercise: return "dumbbell"
            case .interval: return "timer"
            case .route: return "point.topleft.down.to.point.bottomright.curvepath"
            }
        }
    }

    struct TrainedItem: Identifiable, Equatable {
        let id: String
        let title: String
        let kind: ActivityKind
        let count: Int
        let lastCompleted: Date
    }

    struct CompetitionSnapshot: Equatable {
        let wins: Int
        let draws: Int
        let losses: Int
        let uniqueOpponents: Int
        var finished: Int { wins + draws + losses }
        var winPercent: Double {
            finished == 0 ? 0 : Double(wins) / Double(finished) * 100
        }
    }

    /// Uses only participant-accepted, eligible scoring results. In a
    /// multi-person contest, tying for first is a draw; an opponent with a
    /// better result is a loss. No ranking is fabricated from local duels.
    @MainActor
    static func competitions(
        _ store: ChallengeStore,
        athleteID: UUID,
        since: Date?
    ) -> CompetitionSnapshot {
        let signpost = ATHLTHPerformance.begin("ProfileCompetitionCompute")
        defer { ATHLTHPerformance.end("ProfileCompetitionCompute", id: signpost) }
        var won = 0, drawn = 0, lost = 0
        var opponentIDs = Set<UUID>()
        for challenge in store.challenges where challenge.status == .completed {
            guard challenge.hasAcceptedOpponent,
                  let own = challenge.participants.first(where: {
                      $0.userID == athleteID &&
                      ($0.state == .creator || $0.state == .accepted)
                  }) else { continue }

            // Treat a contest's real finish or latest submitted effort as
            // its date, not the invitation/creation date.
            let finish = challenge.rules.endsAt ??
                challenge.attempts.map(\.submittedAt).max()
            if let since {
                guard let finish, finish >= since else { continue }
            }
            let scores = store.leaderboard(for: challenge.id).filter {
                $0.score?.isFinite == true
            }
            guard let myScore = scores.first(where: {
                $0.participant.id == own.id
            })?.score else { continue }
            let opponents = scores.filter {
                $0.participant.userID != athleteID
            }
            guard !opponents.isEmpty else { continue }

            let otherScores = opponents.compactMap(\.score)
            guard !otherScores.isEmpty else { continue }
            for other in opponents {
                if let id = other.participant.userID { opponentIDs.insert(id) }
            }
            let bestOpponent = challenge.rules.scoring.prefersLowerScore
                ? otherScores.min()! : otherScores.max()!
            let delta = myScore - bestOpponent
            // Equality is an explicit scored tie, not a falsely created win.
            if abs(delta) < 0.000_001 {
                drawn += 1
            } else if (challenge.rules.scoring.prefersLowerScore && delta < 0) ||
                        (!challenge.rules.scoring.prefersLowerScore && delta > 0) {
                won += 1
            } else {
                lost += 1
            }
        }
        return CompetitionSnapshot(wins: won, draws: drawn,
                                   losses: lost, uniqueOpponents: opponentIDs.count)
    }

    /// One completed workout counts once for a given exercise, even if it
    /// contains multiple working sets of the same movement.
    static func mostTrained(
        strength: [StrengthWorkoutLog],
        running: [ATHLTHCompletedRunningPerformance],
        phone: [PhoneWorkout]
    ) -> [TrainedItem] {
        struct Aggregate {
            let name: String
            let kind: ActivityKind
            var sessions: Set<UUID>
            var latest: Date
        }
        var counts: [String: Aggregate] = [:]
        func record(_ name: String, kind: ActivityKind,
                    sessionID: UUID, at date: Date, identity: String? = nil) {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            let key = kind.rawValue + "|" +
                (identity ?? clean.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                           locale: .current).lowercased())
            if var item = counts[key] {
                item.sessions.insert(sessionID)
                item.latest = max(item.latest, date)
                counts[key] = item
            } else {
                counts[key] = Aggregate(name: clean, kind: kind,
                                        sessions: [sessionID], latest: date)
            }
        }

        for workout in strength where workout.isFinished {
            for entry in workout.exercises where entry.sets.contains(where: {
                $0.countsTowardTrainingLoad
            }) {
                // The exercise name is the only common identifier between
                // standalone and plan-sourced workouts. This is exercise
                // activity, never the containing strength workout title.
                record(entry.exercise.name, kind: .exercise,
                       sessionID: workout.id,
                       at: entry.completedAt ?? workout.endedAt ?? workout.startedAt)
            }
        }

        // Multiple measured work steps distinguish real structured
        // intervals from a free run or a single unstructured workout.
        for workout in running where workout.workSteps.count >= 2 {
            let name = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let generics: Set<String> = [
                "running", "løping", "run", "løpeøkt", "walking",
                "gåtur", "tredemølle", "indoor running"
            ]
            guard !generics.contains(name.lowercased()) else { continue }
            record(name, kind: .interval, sessionID: workout.id,
                   at: workout.completedAt)
        }

        for workout in phone {
            guard let date = workout.end,
                  let routeID = workout.plannedRouteID,
                  let routeTitle = workout.plannedRouteTitle,
                  !routeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { continue }
            record(routeTitle, kind: .route, sessionID: workout.id,
                   at: date, identity: routeID.uuidString)
        }

        return counts.map { key, entry in
            TrainedItem(id: key, title: entry.name, kind: entry.kind,
                        count: entry.sessions.count, lastCompleted: entry.latest)
        }
        .sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            if $0.lastCompleted != $1.lastCompleted {
                return $0.lastCompleted > $1.lastCompleted
            }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
}

struct ATHLTHProfileCompetitionCard: View {
    @EnvironmentObject private var challenges: ChallengeStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.champagne.rawValue
    let userID: UUID
    /// Another athlete's statistics are limited to competitions loaded for
    /// the current viewer, not their complete private challenge history.
    var limitedToVisibleCompetitions = false
    @State private var period: Period = .month

    private enum Period: String, CaseIterable, Identifiable {
        case month, year, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .month: return ATHLTHLocalization.choose(english: "This month", norwegian: "Denne måneden")
            case .year: return ATHLTHLocalization.choose(english: "This year", norwegian: "I år")
            case .all: return ATHLTHLocalization.choose(english: "All time", norwegian: "Alle tider")
            }
        }
        var startDate: Date? {
            switch self {
            case .all: return nil
            case .month: return Calendar.current.dateInterval(of: .month, for: Date())?.start
            case .year: return Calendar.current.dateInterval(of: .year, for: Date())?.start
            }
        }
    }

    private var stats: ATHLTHProfileHighlights.CompetitionSnapshot {
        ATHLTHProfileHighlights.competitions(
            challenges, athleteID: userID, since: period.startDate
        )
    }
    private var gold: Color { ATHLTHTheme.planGoldInk }
    private var ink: Color { ATHLTHTheme.primaryText }
    private var dim: Color { ATHLTHTheme.secondaryText }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let _ = appearanceTheme
        let snapshot = stats
        return VStack(alignment: .leading, spacing: 15) {
            let headerLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            headerLayout {
                Image(systemName: "trophy.fill")
                    .foregroundStyle(gold)
                    .font(.subheadline)
                    .accessibilityHidden(true)
                Text(tr("Competition statistics", "Konkurransestatistikk"))
                    .font(ATHLTHTrainDesign.cardTitle)
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 5) }
                Menu {
                    ForEach(Period.allCases) { p in
                        Button {
                            period = p
                        } label: {
                            if period == p {
                                Label(p.title, systemImage: "checkmark")
                            } else { Text(p.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(period.title)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(dim)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("athlth-profile-competition-period")
            }

            let resultLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 5))
            resultLayout {
                ring(value: snapshot.wins, label: tr("Wins", "Seire"),
                     fraction: Double(snapshot.wins) / Double(max(snapshot.finished, 1)),
                     tint: Color(red: 0.20, green: 0.62, blue: 0.42))
                ring(value: snapshot.draws, label: tr("Draws", "Uavgjort"),
                     fraction: Double(snapshot.draws) / Double(max(snapshot.finished, 1)),
                     tint: Color.gray)
                ring(value: snapshot.losses, label: tr("Losses", "Tap"),
                     fraction: Double(snapshot.losses) / Double(max(snapshot.finished, 1)),
                     tint: Color(red: 0.82, green: 0.30, blue: 0.31))
                ring(value: Int(snapshot.winPercent.rounded()),
                     label: tr("Win rate", "Vinnprosent"),
                     fraction: snapshot.winPercent / 100,
                     tint: gold, percent: true)
            }

            if limitedToVisibleCompetitions {
                Text(tr(
                    "Only competitions visible to you are included.",
                    "Kun konkurranser du har tilgang til, er inkludert."
                ))
                .font(.caption)
                .foregroundStyle(dim)
                .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle().fill(ATHLTHPlanDesign.warmDivider).frame(height: 0.7)
            let totalsLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 6))
            totalsLayout {
                metric(icon: "bolt.fill", value: "\(snapshot.finished)",
                       label: tr("Finished", "Fullførte"))
                if !dynamicTypeSize.isAccessibilitySize {
                    Rectangle().fill(ATHLTHTheme.neutralCardOutline).frame(width: 1, height: 34)
                }
                metric(icon: "person.2.fill", value: "\(snapshot.uniqueOpponents)",
                       label: tr("Opponents", "Konkurrenter"))
                if !dynamicTypeSize.isAccessibilitySize {
                    Rectangle().fill(ATHLTHTheme.neutralCardOutline).frame(width: 1, height: 34)
                }
                metric(icon: "star.fill", value: "—",
                       label: tr("App ranking", "Rangering"))
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPremiumSurface()
        .accessibilityIdentifier("athlth-profile-competition-statistics")
    }

    private func ring(value: Int, label: String, fraction: Double,
                      tint: Color, percent: Bool = false) -> some View {
        let safeFraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(label).font(.subheadline)
                        Spacer(minLength: 4)
                        Text(percent ? "\(value)%" : "\(value)")
                            .font(.headline.monospacedDigit())
                    }
                    .foregroundStyle(ink)
                    ProgressView(value: safeFraction)
                        .tint(tint)
                        .accessibilityHidden(true)
                }
            } else {
            VStack(spacing: 5) {
            GeometryReader { geo in
                let diameter = min(geo.size.width, 84.0)
                ZStack {
                    Circle().stroke(tint.opacity(0.14), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: safeFraction)
                        .stroke(tint, style: StrokeStyle(lineWidth: 5,
                                                          lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        Text(percent ? "\(value)%" : "\(value)")
                            .font(.system(size: diameter > 65 ? 19 : 16,
                                          weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ink)
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                        Text(label)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(dim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.67)
                    }
                }
                .frame(width: diameter, height: diameter)
                .frame(maxWidth: .infinity)
            }
            .frame(height: 84)
            }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)\(percent ? "%" : "")")
    }

    private func metric(icon: String, value: String, label: String) -> some View {
        VStack(alignment: .center, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon).foregroundStyle(gold)
                    .font(.caption)
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ink)
                    .monospacedDigit()
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The one owner-profile showcase: exactly four equally spaced positions.
struct ATHLTHProfileCompactTrophyCard: View {
    let trophies: [TrophyProgressItem]
    private let gold = ATHLTHPlanDesign.accentInk

    var body: some View {
        NavigationLink {
            TrophyCollectionView(startInCabinet: true)
        } label: {
            HStack(spacing: 0) {
                ForEach(0..<TrophyStore.showcaseLimit, id: \.self) { index in
                    Group {
                        if trophies.indices.contains(index) {
                            ATHLTHTrophyCoreView(trophy: trophies[index], size: 43)
                                .accessibilityLabel(trophies[index].title)
                        } else {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .light))
                                .foregroundStyle(gold.opacity(0.65))
                                .frame(width: 37, height: 43)
                                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
                                .accessibilityLabel(ATHLTHLocalization.choose(english: "Empty trophy slot", norwegian: "Ledig troféplass"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .athlthTrainPaper()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Trophy cabinet", norwegian: "Troféskap"))
        .accessibilityHint(ATHLTHLocalization.choose(english: "Choose up to four awards", norwegian: "Velg opptil fire utmerkelser"))
        .accessibilityIdentifier("athlth-profile-trophy-compact")
    }
}

struct ATHLTHProfileMostTrainedCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let items: [ATHLTHProfileHighlights.TrainedItem]
    @State private var filter: ATHLTHProfileHighlights.ActivityKind = .all
    private var ink: Color { ATHLTHTheme.primaryText }
    private var dim: Color { ATHLTHTheme.secondaryText }
    private var gold: Color { ATHLTHTheme.planGoldInk }

    private var top: [ATHLTHProfileHighlights.TrainedItem] {
        Array(items.filter { filter == .all || $0.kind == filter }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 3) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.caption)
                    .foregroundStyle(gold)
                Text(ATHLTHLocalization.choose(english: "Most trained", norwegian: "Mest trent"))
                    .font(ATHLTHTrainDesign.cardTitle)
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Menu {
                    ForEach(ATHLTHProfileHighlights.ActivityKind.allCases) { kind in
                        Button {
                            filter = kind
                        } label: {
                            if filter == kind {
                                Label(kind.title, systemImage: "checkmark")
                            } else {
                                Label(kind.title, systemImage: kind.icon)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(gold)
                        .font(.subheadline)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(filter.title)
                .accessibilityIdentifier("athlth-profile-most-trained-filter")
            }
            if top.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Your completed exercises, intervals and routes appear here.",
                    norwegian: "Fullførte øvelser, intervaller og ruter vises her."
                ))
                .font(.caption)
                .foregroundStyle(dim)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                ForEach(top.indices, id: \.self) { index in
                    let item = top[index]
                    HStack(alignment: .center, spacing: 6) {
                        Text("\(index + 1).")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(gold)
                            .frame(width: 17, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ink)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(item.kind.title)
                                .font(.caption2)
                                .foregroundStyle(dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 1)
                        Text("\(item.count)×")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(gold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                    if index < top.count - 1 {
                        Divider().overlay(ATHLTHPlanDesign.warmDivider)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
        .athlthPremiumSurface(.standard)
        .accessibilityIdentifier("athlth-profile-most-trained")
    }
}
