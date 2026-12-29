import SwiftUI

/// Who did what, in words. Shared by the overview feed and the full log.
struct ATHLTHClubActivityLine: Identifiable {
    let item: CommunityGroupActivityRecord
    /// Bold first word(s): a name or a username.
    let actor: String?
    let text: String
    let subtitle: String?
    let symbol: String
    let avatar: SocialProfileCard?
    /// Written in the name of the club, so its picture is shown.
    var isFromClub = false
    var id: UUID { item.id }

    static func make(
        _ item: CommunityGroupActivityRecord,
        profile: SocialProfileCard?,
        announcement: CommunityGroupAnnouncementRecord?,
        event: CommunityGroupEventRecord?,
        weeklyChallenge: Bool,
        clubName: String? = nil
    ) -> ATHLTHClubActivityLine {
        let name = profile?.resolvedName
        let handle: String? = profile.map {
            $0.usernameLabel.isEmpty ? $0.resolvedName : $0.usernameLabel
        }
        let member = ATHLTHLocalization.choose(english: "A member", norwegian: "Et medlem")

        func line(_ actor: String?, _ text: String, _ subtitle: String?,
                  _ symbol: String, avatar: Bool = false) -> ATHLTHClubActivityLine {
            ATHLTHClubActivityLine(item: item, actor: actor, text: text, subtitle: subtitle,
                                   symbol: symbol, avatar: avatar ? profile : nil)
        }
        func title(after prefix: String) -> String {
            item.headline.hasPrefix(prefix) ? String(item.headline.dropFirst(prefix.count)) : item.headline
        }

        switch item.kind {
        case "member_joined":
            return line(handle ?? member,
                        ATHLTHLocalization.choose(english: "joined the club", norwegian: "ble med i klubben"),
                        ATHLTHLocalization.choose(english: "New member", norwegian: "Nytt medlem"),
                        "person.badge.plus", avatar: true)
        case "announcement" where announcement?.isFromClub == true || item.headline == "New club post":
            var post = line(clubName ?? ATHLTHLocalization.choose(english: "The club", norwegian: "Klubben"),
                            ATHLTHLocalization.choose(english: "wrote a post", norwegian: "skrev et innlegg"),
                            (announcement?.body ?? item.detail).map { "«" + $0 + "»" }, "text.bubble")
            post.isFromClub = true
            return post
        case "announcement":
            return line(name ?? member,
                        ATHLTHLocalization.choose(english: "wrote a post", norwegian: "skrev et innlegg"),
                        (announcement?.body ?? item.detail).map { "«" + $0 + "»" },
                        "text.bubble", avatar: true)
        case "event_created":
            var subtitle = title(after: "New event: ")
            if let event {
                subtitle += " · " + event.startsAt.formatted(
                    .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            }
            return line(name ?? member,
                        ATHLTHLocalization.choose(english: "planned a group session",
                                                  norwegian: "registrerte en fellesøkt"),
                        subtitle, "calendar.badge.plus")
        case "event_joined":
            return line(handle ?? member,
                        ATHLTHLocalization.choose(english: "is coming", norwegian: "skal være med"),
                        title(after: "Joined session: "), "checkmark", avatar: true)
        case "challenge_created":
            return line(nil,
                        weeklyChallenge
                            ? ATHLTHLocalization.choose(english: "New weekly challenge", norwegian: "Ny ukesutfordring")
                            : ATHLTHLocalization.choose(english: "New challenge", norwegian: "Ny utfordring"),
                        title(after: "New challenge: "), "flag")
        case "challenge_finished":
            let result = challengeResult(item.detail)
            return line(nil,
                        ATHLTHLocalization.choose(english: "Weekly challenge finished", norwegian: "Ukens utfordring er ferdig"),
                        [title(after: "Weekly challenge finished: "), result].filter { !$0.isEmpty }.joined(separator: " · "),
                        "flag.checkered")
        case "competition_created":
            return line(nil,
                        ATHLTHLocalization.choose(english: "Competition created", norwegian: "Konkurranse opprettet"),
                        title(after: "New competition: "), "trophy")
        case "match_accepted":
            let detail = [item.headline, item.detail ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            return line(nil,
                        ATHLTHLocalization.choose(english: "Club match agreed", norwegian: "Klubb mot klubb er avtalt"),
                        detail, "shield.lefthalf.filled")
        default:
            return line(nil, ATHLTHClubActivityPresentation.localizedHeadline(item.headline),
                        item.detail, ATHLTHClubActivityPresentation.icon(kind: item.kind))
        }
    }
}

extension ATHLTHClubActivityLine {
    /// «42 / 40», or how many made it when each member had an own goal.
    static func challengeResult(_ detail: String?) -> String {
        guard let detail else { return "" }
        let suffix = " members"
        guard detail.hasSuffix(suffix) else {
            return ATHLTHLocalization.choose(english: detail, norwegian: detail.replacingOccurrences(of: ".", with: ","))
        }
        let counts = String(detail.dropLast(suffix.count))
        return ATHLTHLocalization.choose(
            english: counts.replacingOccurrences(of: " / ", with: " of ") + " reached the goal",
            norwegian: counts.replacingOccurrences(of: " / ", with: " av ") + " nådde målet")
    }
}

/// One entry in the timeline: avatar or symbol, a sentence, a time and «Heia».
struct ATHLTHClubTimelineRow: View {
    let line: ATHLTHClubActivityLine
    let time: String
    let theme: CommunityClubTheme
    var club: CommunityGroupRecord?
    let showsConnector: Bool
    let cheerCount: Int
    let cheered: Bool
    let onCheer: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                if line.isFromClub, let club {
                    CommunityGroupIdentityAvatar(group: club, size: 40)
                } else if let avatar = line.avatar {
                    CommunityGroupProfileAvatar(profile: avatar, size: 40)
                } else {
                    Image(systemName: line.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.forest)
                        .frame(width: 40, height: 40)
                        .background(theme.mint, in: Circle())
                }
                if showsConnector {
                    Rectangle()
                        .fill(ATHLTHPlanDesign.ink.opacity(0.10))
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                sentence
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle = line.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(2)
                }
                if let onCheer {
                    Button(action: onCheer) {
                        HStack(spacing: 5) {
                            Image(systemName: cheered ? "hands.clap.fill" : "hands.clap")
                            Text(cheerCount > 0
                                 ? "\(ATHLTHLocalization.choose(english: "Cheer", norwegian: "Heia")) · \(cheerCount)"
                                 : ATHLTHLocalization.choose(english: "Cheer", norwegian: "Heia"))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(cheered ? theme.forest : ATHLTHPlanDesign.secondaryInk)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(cheered ? theme.mint : Color.clear, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(ATHLTHPlanDesign.ink.opacity(cheered ? 0 : 0.10), lineWidth: 1)
                        }
                        .frame(minHeight: 36)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(cheered ? .isSelected : [])
                }
            }
            .padding(.bottom, showsConnector ? 12 : 0)

            Spacer(minLength: 4)

            Text(time)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sentence: Text {
        if let actor = line.actor {
            Text("\(Text(actor).fontWeight(.semibold)) \(line.text)")
        } else {
            Text(line.text).fontWeight(.medium)
        }
    }
}

/// Final score between two clubs, loaded from the server's own result.
struct ATHLTHClubResultCard: View {
    let matchID: UUID
    let fallbackTitle: String
    let theme: CommunityClubTheme

    @State private var result: Score?
    @State private var teams: [ATHLTHClubLobby.Team] = []

    private struct Score: Decodable {
        let state: String
        let home_score: Double?
        let away_score: Double?
        let winner: String?
    }
    private struct Params: Encodable { let p_match: UUID }

    private struct Known {
        let score: Score
        let teams: [ATHLTHClubLobby.Team]
    }
    /// A finished match does not change, so scrolling past it asks only once.
    @MainActor private static var known: [UUID: Known] = [:]

    var body: some View {
        let result = self.result ?? Self.known[matchID]?.score
        let teams = self.teams.isEmpty ? Self.known[matchID]?.teams ?? [] : self.teams
        VStack(spacing: 14) {
            ATHLTHClubKicker(
                text: ATHLTHLocalization.choose(english: "Club match · result",
                                                norwegian: "Klubb mot klubb · resultat"),
                color: theme.cardSecondaryInk)
            if let result, teams.count == 2 {
                HStack(alignment: .top, spacing: 8) {
                    team(teams[0])
                    Text(score(result))
                        .font(.system(size: 36, weight: .semibold, design: .serif))
                        .foregroundStyle(theme.cardInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 8)
                    team(teams[1])
                }
                Text(verdict(result, teams: teams))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.highlight)
            } else {
                Text(fallbackTitle)
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(theme.cardInk)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(theme.cardFill, in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
        .task(id: matchID) {
            guard Self.known[matchID] == nil else { return }
            let client = SupabaseEnvironment.client
            async let score: Score = client
                .rpc("arena_club_match_result", params: Params(p_match: matchID))
                .execute().value
            async let lobby = ATHLTHClubLobby.load(matchID)
            let loadedScore = try? await score
            let loadedTeams = (try? await lobby)?.teams ?? []
            self.result = loadedScore
            self.teams = loadedTeams
            if let loadedScore, loadedTeams.count == 2, loadedScore.home_score != nil, loadedScore.away_score != nil {
                Self.known[matchID] = Known(score: loadedScore, teams: loadedTeams)
            }
        }
    }

    private func team(_ team: ATHLTHClubLobby.Team) -> some View {
        VStack(spacing: 8) {
            ATHLTHClubCrest(imageURL: team.imageURL, themeKey: team.themeKey, size: 54)
            Text(team.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.cardInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    private func score(_ result: Score) -> String {
        guard let home = result.home_score, let away = result.away_score else { return "–" }
        func short(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(value == value.rounded() ? 0 : 1)))
        }
        return short(home) + " – " + short(away)
    }

    private func verdict(_ result: Score, teams: [ATHLTHClubLobby.Team]) -> String {
        switch result.winner {
        case "home":
            return ATHLTHLocalization.choose(english: "Victory for \(teams[0].name)", norwegian: "Seier til \(teams[0].name)")
        case "away":
            return ATHLTHLocalization.choose(english: "Victory for \(teams[1].name)", norwegian: "Seier til \(teams[1].name)")
        case "draw":
            return ATHLTHLocalization.choose(english: "Draw", norwegian: "Uavgjort")
        default:
            return fallbackTitle
        }
    }
}

/// A club's picture, or its colour when it has none.
struct ATHLTHClubCrest: View {
    let imageURL: String?
    let themeKey: String?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let imageURL, !imageURL.isEmpty {
                ATHLTHArtworkImage(reference: imageURL, fallbackAssetName: "CommunityHero",
                                   maxPixelSize: Int(size * 3))
            } else {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CommunityClubTheme.resolve(themeKey).gradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.26))
        .overlay { RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(.white.opacity(0.22), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// The log split into days, with result cards standing on their own.
struct ATHLTHClubLogSection: Identifiable {
    enum Period: Int, CaseIterable {
        case today, yesterday, week, earlier
    }

    struct Run: Identifiable {
        let lines: [ATHLTHClubActivityLine]
        let result: ATHLTHClubActivityLine?
        var id: UUID { result?.id ?? lines.first?.id ?? UUID() }
    }

    let period: Period
    let runs: [Run]
    var id: Int { period.rawValue }

    var title: String {
        switch period {
        case .today: ATHLTHLocalization.choose(english: "Today", norwegian: "I dag")
        case .yesterday: ATHLTHLocalization.choose(english: "Yesterday", norwegian: "I går")
        case .week: ATHLTHLocalization.choose(english: "Earlier this week", norwegian: "Tidligere denne uken")
        case .earlier: ATHLTHLocalization.choose(english: "Earlier", norwegian: "Tidligere")
        }
    }

    func time(_ date: Date) -> String {
        switch period {
        case .today, .yesterday: date.formatted(date: .omitted, time: .shortened)
        case .week: date.formatted(.dateTime.weekday(.abbreviated))
        case .earlier: date.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    static func period(of date: Date, now: Date = Date(), calendar: Calendar = .current) -> Period {
        let today = calendar.startOfDay(for: now)
        if date >= today { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), date >= yesterday {
            return .yesterday
        }
        if let week = calendar.date(byAdding: .day, value: -6, to: today), date >= week { return .week }
        return .earlier
    }

    /// `lines` must already be newest first.
    static func make(_ lines: [ATHLTHClubActivityLine], now: Date = Date()) -> [ATHLTHClubLogSection] {
        Period.allCases.compactMap { period in
            let inside = lines.filter { self.period(of: $0.item.createdAt, now: now) == period }
            guard !inside.isEmpty else { return nil }
            var runs: [Run] = []
            var pending: [ATHLTHClubActivityLine] = []
            for line in inside {
                if line.item.kind == "match_result" {
                    if !pending.isEmpty { runs.append(Run(lines: pending, result: nil)); pending = [] }
                    runs.append(Run(lines: [], result: line))
                } else {
                    pending.append(line)
                }
            }
            if !pending.isEmpty { runs.append(Run(lines: pending, result: nil)) }
            return ATHLTHClubLogSection(period: period, runs: runs)
        }
    }

    /// Short age for the overview: «2 t», «7 d».
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(Int(now.timeIntervalSince(date)), 0)
        if seconds < 60 { return ATHLTHLocalization.choose(english: "now", norwegian: "nå") }
        if seconds < 3_600 { return "\(seconds / 60) min" }
        if seconds < 86_400 { return "\(seconds / 3_600) \(ATHLTHLocalization.choose(english: "h", norwegian: "t"))" }
        return "\(seconds / 86_400) d"
    }
}
