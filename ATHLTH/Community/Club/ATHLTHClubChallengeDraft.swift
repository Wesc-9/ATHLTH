import Foundation

struct ATHLTHClubMatchCreateParams: Encodable {
    let p_challenger: UUID
    let p_opponent: UUID
    let p_title: String
    let p_format: String
    let p_starts_at: Date
    let p_ends_at: Date
    let p_aggregation: String
    let p_metric: String
    let p_team_size: Int
    let p_exercise: UUID?
    let p_registration_deadline: Date
    let p_lineup_deadline: Date
    let p_selection_mode: String
    let p_short_team_policy: String
    let p_minimum_team_size: Int
    let p_yellow_cards: Bool
    let p_captain_double: Bool
    let p_absence_percent: Int
    let p_mvp_points: Int
    let p_template: UUID?
    let p_weight_reps: Int
    let p_weight_basis: String

    enum CodingKeys: String, CodingKey {
        case p_registration_deadline, p_lineup_deadline, p_selection_mode, p_short_team_policy, p_minimum_team_size
        case p_yellow_cards, p_captain_double, p_absence_percent, p_mvp_points
        case p_template, p_weight_reps, p_weight_basis
        case p_challenger, p_opponent, p_title, p_format, p_starts_at, p_ends_at
        case p_aggregation, p_metric, p_team_size, p_exercise
    }

    // Every key is sent, also when it is null: the server matches on names.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_challenger, forKey: .p_challenger)
        try c.encode(p_opponent, forKey: .p_opponent)
        try c.encode(p_title, forKey: .p_title)
        try c.encode(p_format, forKey: .p_format)
        try c.encode(p_starts_at, forKey: .p_starts_at)
        try c.encode(p_ends_at, forKey: .p_ends_at)
        try c.encode(p_aggregation, forKey: .p_aggregation)
        try c.encode(p_metric, forKey: .p_metric)
        try c.encode(p_team_size, forKey: .p_team_size)
        try c.encode(p_exercise, forKey: .p_exercise)
        try c.encode(p_registration_deadline, forKey: .p_registration_deadline)
        try c.encode(p_lineup_deadline, forKey: .p_lineup_deadline)
        try c.encode(p_selection_mode, forKey: .p_selection_mode)
        try c.encode(p_short_team_policy, forKey: .p_short_team_policy)
        try c.encode(p_minimum_team_size, forKey: .p_minimum_team_size)
        try c.encode(p_yellow_cards, forKey: .p_yellow_cards)
        try c.encode(p_captain_double, forKey: .p_captain_double)
        try c.encode(p_absence_percent, forKey: .p_absence_percent)
        try c.encode(p_mvp_points, forKey: .p_mvp_points)
        try c.encode(p_template, forKey: .p_template)
        try c.encode(p_weight_reps, forKey: .p_weight_reps)
        try c.encode(p_weight_basis, forKey: .p_weight_basis)
    }
}

struct ATHLTHClubSeriesParams: Encodable {
    let p_title: String
    let p_rounds: [ATHLTHClubMatchCreateParams]
}

/// What the teams are measured in.
struct ATHLTHClubMeasurement: Equatable {
    var metric = "time"
    var exerciseID: UUID?
    var templateID: UUID?
    /// The chosen exercise or distance, for the title and the summary.
    var name = ""
    var weightReps = 1
    var weightBasis = "totalKilograms"
    var routeID: UUID?
    var routeName = ""
    var formatKind: String?

    /// Time and distance follow a fixed Arena distance or duration.
    var usesTemplate: Bool { metric == "time" || metric == "distance" }
    var isComplete: Bool { usesTemplate ? templateID != nil : exerciseID != nil }

    mutating func change(to metric: String) {
        guard metric != self.metric else { return }
        self.metric = metric
        exerciseID = nil; templateID = nil; name = ""
        routeID = nil; routeName = ""; formatKind = nil
    }
}

/// One more exercise in the same match, with its own team and time.
struct ATHLTHClubRoundDraft: Identifiable {
    let id = UUID()
    var title = ""
    var measurement = ATHLTHClubMeasurement(metric: "repetitions")
    var teamSize = 3
    var lineupDeadline: Date
    var startsAt: Date
    var endsAt: Date

    /// The athlete's own name, otherwise the exercise's.
    var resolvedTitle: String {
        let own = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? measurement.name : own
    }
}

/// A challenge to another club while it is being filled in.
struct ATHLTHClubChallengeDraft {
    enum Missing: Equatable { case club, opponent, measurement, title, dates, rounds }

    var source: UUID?
    var opponent: UUID?
    var measurement = ATHLTHClubMeasurement()
    var teamSize = 3
    var aggregation = "average"
    /// Picks our own team. Nil leaves it to the club's own coach.
    var coach: UUID?
    var startsAt: Date
    var endsAt: Date

    // «Flere valg»
    var title = ""
    var format = "team"
    var ownDeadlines = false
    var ownRegistration: Date
    var ownLineup: Date
    var selectionMode = "manual"
    var shortTeamPolicy = "cancel"
    var minimumTeamSize = 2
    var yellowCards = false
    var captainDouble = false
    var absencePercent = 0
    var mvpPoints = 0
    var firstRoundTitle = ""
    var extraRounds: [ATHLTHClubRoundDraft] = []

    init(source: UUID? = nil, opponent: UUID? = nil, now: Date = Date(), calendar: Calendar = .current) {
        self.source = source
        self.opponent = opponent
        // A whole week from a Monday, with time to answer and sign up first.
        let earliest = now.addingTimeInterval(3 * 86_400)
        let start = calendar.nextDate(after: earliest, matching: DateComponents(hour: 8, weekday: 2),
                                      matchingPolicy: .nextTime) ?? earliest
        startsAt = start
        endsAt = calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        let deadlines = Self.deadlines(start: start, now: now)
        ownRegistration = deadlines.registration
        ownLineup = deadlines.lineup
    }

    /// Sign-up closes first, then the clubs pick their teams, then it starts.
    /// Each step gets up to a day, and never more than a quarter of the time.
    static func deadlines(start: Date, now: Date) -> (registration: Date, lineup: Date) {
        let step = max(60, min(86_400, start.timeIntervalSince(now) / 4))
        return (start.addingTimeInterval(-2 * step), start.addingTimeInterval(-step))
    }

    func registration(now: Date) -> Date {
        ownDeadlines ? ownRegistration : Self.deadlines(start: startsAt, now: now).registration
    }

    func lineup(now: Date) -> Date {
        ownDeadlines ? ownLineup : Self.deadlines(start: startsAt, now: now).lineup
    }

    /// One against one can be a single duel. The other ways to count are about
    /// a team, which has at least two.
    static func teamSizes(_ aggregation: String) -> ClosedRange<Int> {
        aggregation == "points" ? 1...20 : 2...20
    }

    mutating func count(by value: String) {
        guard value != aggregation else { return }
        if value == "points" {
            teamSize = 1
        } else if aggregation == "points" {
            teamSize = max(3, teamSize)
            for index in extraRounds.indices { extraRounds[index].teamSize = max(2, extraRounds[index].teamSize) }
        }
        aggregation = value
    }

    /// Keeps the length. Exercises that come after move along.
    mutating func moveStart(to date: Date) {
        let length = endsAt.timeIntervalSince(startsAt)
        startsAt = date
        moveEnd(to: date.addingTimeInterval(max(3_600, length)))
    }

    mutating func moveEnd(to date: Date) {
        let end = max(date, startsAt.addingTimeInterval(3_600))
        shiftRounds(from: 0, by: end.timeIntervalSince(endsAt))
        endsAt = end
    }

    private mutating func shiftRounds(from first: Int, by seconds: TimeInterval) {
        guard seconds != 0 else { return }
        for index in extraRounds.indices where index >= first {
            extraRounds[index].lineupDeadline += seconds
            extraRounds[index].startsAt += seconds
            extraRounds[index].endsAt += seconds
        }
    }

    func resolvedTitle(sourceName: String, opponentName: String) -> String {
        let own = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard own.isEmpty else { return own }
        let names = sourceName + ATHLTHLocalization.choose(english: " vs ", norwegian: " mot ") + opponentName
        return String(names.prefix(80))
    }

    var resolvedFirstRoundTitle: String {
        let own = firstRoundTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? measurement.name : own
    }

    /// The first thing that stops the challenge from being sent.
    func missing(now: Date = Date()) -> Missing? {
        if source == nil { return .club }
        if opponent == nil || opponent == source { return .opponent }
        if format == "team", !measurement.isComplete { return .measurement }
        let own = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty, !(3...80).contains(own.count) { return .title }
        let registration = self.registration(now: now), lineup = self.lineup(now: now)
        guard registration > now, lineup > registration, startsAt > lineup, endsAt > startsAt else { return .dates }
        if format == "team", !extraRounds.isEmpty, !roundsAreValid(registration: registration) { return .rounds }
        return nil
    }

    private func roundsAreValid(registration: Date) -> Bool {
        guard (3...80).contains(resolvedFirstRoundTitle.count) else { return false }
        var previousEnd = endsAt
        for round in extraRounds {
            guard round.measurement.isComplete, (3...80).contains(round.resolvedTitle.count),
                  round.lineupDeadline > registration, round.startsAt > round.lineupDeadline,
                  round.startsAt >= previousEnd, round.endsAt > round.startsAt else { return false }
            previousEnd = round.endsAt
        }
        return true
    }

    /// The next exercise starts after the last one, with time to pick a team.
    func nextRound() -> ATHLTHClubRoundDraft {
        let previousEnd = extraRounds.last?.endsAt ?? endsAt
        var round = ATHLTHClubRoundDraft(lineupDeadline: previousEnd.addingTimeInterval(3_600),
                                         startsAt: previousEnd.addingTimeInterval(7_200),
                                         endsAt: previousEnd.addingTimeInterval(7_200 + 86_400))
        round.teamSize = teamSize
        return round
    }

    mutating func addRound() { extraRounds.append(nextRound()) }

    /// Where an exercise can start at the earliest: when the one before ends.
    func earliestStart(ofRound id: UUID?) -> Date {
        guard let index = extraRounds.firstIndex(where: { $0.id == id }) else {
            return extraRounds.last?.endsAt ?? endsAt
        }
        return index == 0 ? endsAt : extraRounds[index - 1].endsAt
    }

    /// Saves an exercise that comes after the first. Later ones move along.
    mutating func save(_ edit: ATHLTHClubExerciseEdit, round id: UUID?) {
        if id == nil { addRound() }
        guard let index = id == nil ? extraRounds.indices.last : extraRounds.firstIndex(where: { $0.id == id }) else { return }
        shiftRounds(from: index + 1, by: edit.endsAt.timeIntervalSince(extraRounds[index].endsAt))
        extraRounds[index].measurement = edit.measurement
        extraRounds[index].teamSize = edit.teamSize
        extraRounds[index].startsAt = edit.startsAt
        extraRounds[index].endsAt = edit.endsAt
        extraRounds[index].lineupDeadline = edit.startsAt.addingTimeInterval(-3_600)
    }

    /// Nil removes the first exercise. The second then takes its place.
    mutating func removeExercise(_ id: UUID?) {
        if let id {
            extraRounds.removeAll { $0.id == id }
        } else if let next = extraRounds.first {
            measurement = next.measurement
            teamSize = next.teamSize
            extraRounds.removeFirst()
        } else {
            measurement = ATHLTHClubMeasurement()
        }
    }

    /// One entry per exercise. Nil while something is missing.
    func parameters(title: String, now: Date = Date()) -> [ATHLTHClubMatchCreateParams]? {
        guard missing(now: now) == nil, let source, let opponent else { return nil }
        let registration = self.registration(now: now)
        let points = aggregation == "points"
        func entry(_ name: String, _ item: ATHLTHClubMeasurement, size: Int,
                   lineup: Date, start: Date, end: Date) -> ATHLTHClubMatchCreateParams {
            ATHLTHClubMatchCreateParams(
                p_challenger: source, p_opponent: opponent, p_title: name, p_format: format,
                p_starts_at: start, p_ends_at: end, p_aggregation: aggregation, p_metric: item.metric,
                p_team_size: size, p_exercise: item.usesTemplate ? nil : item.exerciseID,
                p_registration_deadline: registration, p_lineup_deadline: lineup,
                p_selection_mode: selectionMode,
                p_short_team_policy: ClubAgreementRules.policy(shortTeamPolicy, metric: item.metric, aggregation: aggregation),
                p_minimum_team_size: shortTeamPolicy == "cancel" ? size : min(size, minimumTeamSize),
                p_yellow_cards: points && yellowCards, p_captain_double: points && captainDouble,
                p_absence_percent: points ? 0 : absencePercent, p_mvp_points: points ? mvpPoints : 0,
                p_template: item.usesTemplate ? item.templateID : nil,
                p_weight_reps: item.weightReps, p_weight_basis: item.weightBasis)
        }
        let isSeries = format == "team" && !extraRounds.isEmpty
        let first = entry(isSeries ? resolvedFirstRoundTitle : title, measurement, size: teamSize,
                          lineup: self.lineup(now: now), start: startsAt, end: endsAt)
        guard isSeries else { return [first] }
        return [first] + extraRounds.map {
            entry($0.resolvedTitle, $0.measurement, size: $0.teamSize,
                  lineup: $0.lineupDeadline, start: $0.startsAt, end: $0.endsAt)
        }
    }
}

/// Where a match between two clubs is right now, said so that anyone in the
/// club understands it. An agreement that was later called off is called off.
enum ATHLTHClubMatchStage: Equatable {
    case awaitingYou, awaitingOpponent, unanswered
    case signUp, selection, starting, live
    case finished, calledOff, declined, withdrawn

    enum Group: Int, CaseIterable { case answer, active, waiting, past }

    static func resolve(
        status: String, scheduleState: String?, registrationCloses: Date, lineupCloses: Date,
        startsAt: Date, endsAt: Date, canAnswer: Bool, now: Date
    ) -> Self {
        switch status {
        case "declined": return .declined
        case "cancelled": return .withdrawn
        case "accepted":
            if scheduleState == "cancelled" { return .calledOff }
            if scheduleState == "completed" || endsAt <= now { return .finished }
            if startsAt <= now { return .live }
            if registrationCloses > now { return .signUp }
            return lineupCloses > now ? .selection : .starting
        default:
            if registrationCloses <= now || startsAt <= now { return .unanswered }
            return canAnswer ? .awaitingYou : .awaitingOpponent
        }
    }

    var group: Group {
        switch self {
        case .awaitingYou: return .answer
        case .signUp, .selection, .starting, .live: return .active
        case .awaitingOpponent, .unanswered: return .waiting
        case .finished, .calledOff, .declined, .withdrawn: return .past
        }
    }

    var title: String {
        func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
        switch self {
        case .awaitingYou: return tr("Needs your answer", "Venter på svar fra dere")
        case .awaitingOpponent: return tr("Awaiting answer", "Venter på svar")
        case .unanswered: return tr("Not answered in time", "Ikke besvart i tide")
        case .signUp: return tr("Sign-up open", "Påmelding åpen")
        case .selection: return tr("Teams being picked", "Lagene velges")
        case .starting: return tr("Starting soon", "Starter snart")
        case .live: return tr("In progress", "Pågår")
        case .finished: return tr("Finished", "Ferdig")
        case .calledOff: return tr("Called off", "Avlyst")
        case .declined: return tr("Declined", "Avslått")
        case .withdrawn: return tr("Withdrawn", "Trukket")
        }
    }
}

extension ATHLTHClubMatchProposal {
    func stage(canAnswer: Bool, now: Date = Date()) -> ATHLTHClubMatchStage {
        .resolve(status: status, scheduleState: scheduleState, registrationCloses: registrationCloses,
                 lineupCloses: lineupCloses, startsAt: startsAt, endsAt: endsAt, canAnswer: canAnswer, now: now)
    }

    /// One sentence about what happens now.
    func explanation(_ stage: ATHLTHClubMatchStage, reason: String? = nil) -> String {
        func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
        func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute()) }
        switch stage {
        case .awaitingYou:
            return tr("\(challengerName) has challenged you. Approve before \(day(registrationCloses)), so members have time to sign up.",
                      "\(challengerName) har utfordret dere. Godkjenn før \(day(registrationCloses)), så medlemmene rekker å melde seg på.")
        case .awaitingOpponent:
            return tr("\(opponentName) must approve before \(day(registrationCloses)). Then members of both clubs can sign up.",
                      "\(opponentName) må godkjenne før \(day(registrationCloses)). Da kan medlemmene i begge klubber melde seg på.")
        case .unanswered:
            return tr("The challenge was not answered before sign-up closed.",
                      "Utfordringen ble ikke besvart før påmeldingen stengte.")
        case .signUp:
            return tr("Both clubs have said yes. Members can sign up until \(day(registrationCloses)).",
                      "Begge klubbene har sagt ja. Medlemmene kan melde seg på til \(day(registrationCloses)).")
        case .selection:
            return tr("Sign-up has closed. The clubs are picking their teams until \(day(lineupCloses)).",
                      "Påmeldingen er stengt. Klubbene velger lagene sine til \(day(lineupCloses)).")
        case .starting:
            return tr("The team deadline has passed. The match starts \(day(startsAt)).",
                      "Fristen for lagene er ute. Oppgjøret starter \(day(startsAt)).")
        case .live:
            return tr("The match is on until \(day(endsAt)).", "Oppgjøret pågår til \(day(endsAt)).")
        case .finished:
            return tr("The match is over.", "Oppgjøret er over.")
        case .calledOff:
            let start = tr("The clubs had agreed on this match, but it was called off and does not count.",
                           "Klubbene var enige om oppgjøret, men det ble avlyst og teller ikke.")
            return reason.map { start + " " + ATHLTHClubSchedulePolicy.reasonLabel($0) } ?? start
        case .declined:
            return tr("\(opponentName) said no to the challenge.", "\(opponentName) takket nei til utfordringen.")
        case .withdrawn:
            return tr("\(challengerName) withdrew the challenge.", "\(challengerName) trakk utfordringen.")
        }
    }
}
