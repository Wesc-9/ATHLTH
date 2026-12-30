import SwiftUI

/// Small spaced capitals above a card title.
struct ATHLTHClubKicker: View {
    let text: String
    var color: Color = ATHLTHPlanDesign.secondaryInk

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.4)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

/// The next shared session, with sign-up straight from the club page.
struct ATHLTHClubNextSessionCard: View {
    let group: CommunityGroupRecord
    let event: CommunityGroupEventRecord
    let start: Date
    let going: [SocialProfileCard]
    let goingCount: Int
    let isGoing: Bool
    let saving: Bool
    let onToggle: () -> Void

    private var theme: CommunityClubTheme { group.clubTheme }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ATHLTHClubKicker(text: ATHLTHLocalization.choose(english: "Next group session", norwegian: "Neste fellesøkt"))
            NavigationLink {
                CommunityGroupEventDetailView(group: group, event: event)
            } label: {
                HStack(spacing: 14) {
                    VStack(spacing: 2) {
                        Text(start, format: .dateTime.weekday(.abbreviated))
                            .font(.caption2.weight(.bold))
                            .textCase(.uppercase)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Text(start, format: .dateTime.day())
                            .font(.system(.title, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    .frame(width: 56, height: 62)
                    .background(theme.mint, in: .rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.title)
                            .font(.system(.title3, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Divider()
            HStack(spacing: 10) {
                ATHLTHClubAvatarStack(profiles: going, size: 28)
                Text(ATHLTHLocalization.choose(english: "\(goingCount) going", norwegian: "\(goingCount) kommer"))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Spacer(minLength: 4)
                Button(action: onToggle) {
                    Label(isGoing
                          ? ATHLTHLocalization.choose(english: "Signed up", norwegian: "Påmeldt")
                          : ATHLTHLocalization.choose(english: "I'm in", norwegian: "Jeg kommer"),
                          systemImage: isGoing ? "checkmark" : "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isGoing ? ATHLTHPlanDesign.ink : Color.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .background(isGoing ? theme.mint : theme.forest, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(saving)
            }
        }
        .padding(16)
        .athlthPlanCard(radius: 24)
    }

    private var detail: String {
        let time = start.formatted(date: .omitted, time: .shortened)
        let place = event.meetingName.trimmingCharacters(in: .whitespacesAndNewlines)
        return place.isEmpty ? time : time + " · " + place
    }
}

struct ATHLTHClubAvatarStack: View {
    let profiles: [SocialProfileCard]
    var size: CGFloat = 30
    var limit = 4
    var ring: Color = .white
    /// Everyone, also those who do not fit. Shown as «+4» last in the row.
    var total: Int?

    var body: some View {
        let shown = profiles.prefix(limit)
        let hidden = (total ?? 0) - shown.count
        HStack(spacing: -size * 0.3) {
            ForEach(Array(shown), id: \.userID) { profile in
                CommunityGroupProfileAvatar(profile: profile, size: size)
                    .overlay { Circle().strokeBorder(ring, lineWidth: 2) }
            }
            if hidden > 0 && !shown.isEmpty {
                Text("+\(hidden)")
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.09, green: 0.12, blue: 0.16))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(3)
                    .frame(width: size, height: size)
                    .background(Color(red: 0.87, green: 0.90, blue: 0.93), in: Circle())
                    .overlay { Circle().strokeBorder(ring, lineWidth: 2) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Who has trained the most during the last seven days.
struct ATHLTHClubRankingCard: View {
    struct Row: Identifiable {
        let id: UUID
        let name: String
        let profile: SocialProfileCard?
        let count: Int
    }

    let theme: CommunityClubTheme
    let rows: [Row]
    let isViewer: (UUID) -> Bool
    @State private var showsAll = false

    private var best: Int { max(rows.first?.count ?? 0, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    ATHLTHClubKicker(
                        text: ATHLTHLocalization.choose(english: "Last 7 days", norwegian: "Siste 7 dager"),
                        color: theme.cardSecondaryInk)
                    Text(ATHLTHLocalization.choose(english: "Most active", norwegian: "Mest aktive"))
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .foregroundStyle(theme.cardInk)
                }
                Spacer()
                if rows.count > 3 {
                    Button(showsAll
                           ? ATHLTHLocalization.choose(english: "Show less", norwegian: "Vis færre")
                           : ATHLTHLocalization.choose(english: "See all", norwegian: "Se alle")) {
                        withAnimation(.easeOut(duration: 0.18)) { showsAll.toggle() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.cardSecondaryInk)
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                }
            }
            if rows.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "No sessions yet this week. Be the first on the board.",
                    norwegian: "Ingen økter ennå denne uken. Bli den første på tavlen."))
                    .font(.subheadline)
                    .foregroundStyle(theme.cardSecondaryInk)
            } else {
                VStack(spacing: 14) {
                    ForEach(Array(rows.prefix(showsAll ? 20 : 3).enumerated()), id: \.element.id) { index, row in
                        line(row, place: index + 1)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.cardFill)
                .shadow(color: theme.forest.opacity(0.18), radius: 14, y: 6)
        }
    }

    private func line(_ row: Row, place: Int) -> some View {
        HStack(spacing: 12) {
            Text("\(place)")
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(place == 1 ? theme.highlight : theme.cardSecondaryInk)
                .frame(width: 20)
            if let profile = row.profile {
                CommunityGroupProfileAvatar(profile: profile, size: 38)
            } else {
                ATHLTHInitialsAvatar(account: row.id, name: row.name, size: 38)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(isViewer(row.id)
                     ? row.name + " · " + ATHLTHLocalization.choose(english: "you", norwegian: "deg")
                     : row.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.cardInk)
                    .lineLimit(1)
                GeometryReader { size in
                    Capsule().fill(theme.cardInk.opacity(0.12))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(place == 1 ? theme.highlight : theme.cardInk.opacity(0.72))
                                .frame(width: size.size.width * CGFloat(row.count) / CGFloat(best))
                        }
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(row.count)")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(theme.cardInk)
                ATHLTHClubKicker(
                    text: row.count == 1
                        ? ATHLTHLocalization.choose(english: "Session", norwegian: "Økt")
                        : ATHLTHLocalization.choose(english: "Sessions", norwegian: "Økter"),
                    color: theme.cardSecondaryInk)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The large button at the bottom of a club page.
struct ATHLTHClubBottomLabel: View {
    let title: String
    let symbol: String
    let theme: CommunityClubTheme
    var busy = false

    var body: some View {
        HStack(spacing: 9) {
            if busy { ProgressView().tint(.white) } else { Image(systemName: symbol) }
            Text(title).lineLimit(1).minimumScaleFactor(0.75)
        }
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(theme.gradient, in: .rect(cornerRadius: 18))
        .contentShape(.rect(cornerRadius: 18))
    }
}

extension View {
    func athlthClubBottomBar() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .background(ATHLTHPlanDesign.canvas)
    }
}

/// The club's weekly challenge as one picture with everything inside it, in
/// the look of Community's weekly challenge. Every member takes part.
struct ATHLTHClubWeeklyCard: View {
    let group: CommunityGroupRecord
    let challenge: CommunityGroupChallengeRecord?
    let progress: Double
    /// How many have reached a goal that each member has alone.
    let finishers: Int
    let members: [SocialProfileCard]
    let memberCount: Int
    /// Set for those who can start and plan weekly challenges.
    let onPlan: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let challenge {
                NavigationLink {
                    CommunityGroupChallengeDetailView(group: group, challenge: challenge)
                } label: {
                    current(challenge)
                }
                .buttonStyle(.plain)
            } else {
                badge(ATHLTHLocalization.choose(english: "Weekly challenge", norwegian: "Ukens utfordring"))
                Text(ATHLTHLocalization.choose(english: "Something to do together", norwegian: "Noe å få til sammen"))
                    .font(.system(.title, design: .serif).weight(.semibold))
                    .foregroundStyle(.white)
                Text(ATHLTHLocalization.choose(
                    english: "Everyone in the club is in from the start.",
                    norwegian: "Alle i klubben er med fra start."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.94))
                Spacer(minLength: 8)
            }
            if let onPlan {
                Button(action: onPlan) {
                    Label(challenge == nil
                          ? ATHLTHLocalization.choose(english: "Start a weekly challenge", norwegian: "Start ukens utfordring")
                          : ATHLTHLocalization.choose(english: "Plan the coming weeks", norwegian: "Planlegg ukene fremover"),
                          systemImage: challenge == nil ? "trophy" : "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(.black.opacity(0.32), in: .rect(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.32), lineWidth: 1) }
                        .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .leading)
        .background { picture }
        .clipShape(.rect(cornerRadius: 24))
        .accessibilityIdentifier("athlth-club-weekly-challenge")
    }

    private func badge(_ text: String) -> some View {
        Label(text, systemImage: "trophy.fill")
            .font(.caption2.bold())
            .textCase(.uppercase)
            .tracking(0.7)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(ATHLTHTrainDesign.paleGold, in: Capsule())
    }

    private func current(_ challenge: CommunityGroupChallengeRecord) -> some View {
        let counts = challenge.targetValue > 0 && challenge.metric != .fastestTime
        return VStack(alignment: .leading, spacing: 8) {
            badge(challenge.challengeKind == "weekly"
                ? ATHLTHLocalization.choose(english: "Weekly challenge", norwegian: "Ukens utfordring")
                : ATHLTHLocalization.choose(english: "Club challenge", norwegian: "Klubbutfordring"))
            Text(challenge.title)
                .font(.system(.title, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if !challenge.summary.isEmpty {
                Text(challenge.summary)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            if counts { status(challenge) }
            HStack(spacing: 10) {
                ATHLTHClubAvatarStack(profiles: members, size: 28, limit: 3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(challenge.challengeKind == "weekly"
                         ? ATHLTHLocalization.choose(english: "Everyone is in · \(memberCount)", norwegian: "Alle er med · \(memberCount)")
                         : ATHLTHLocalization.choose(english: "Members: \(memberCount)", norwegian: "Medlemmer: \(memberCount)"))
                    Label(challenge.clubTiming(), systemImage: "clock")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: 38, height: 38)
                    .background(.white, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func status(_ challenge: CommunityGroupChallengeRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(challenge.isGoalPerMember
                     ? ATHLTHLocalization.choose(english: "Your progress", norwegian: "Din fremgang")
                     : ATHLTHLocalization.choose(english: "The club together", norwegian: "Klubben sammen"))
                Spacer(minLength: 8)
                Text(progress >= challenge.targetValue
                     ? ATHLTHLocalization.choose(english: "Goal reached", norwegian: "Mål nådd")
                     : "\(amount(progress)) / \(ATHLTHClubWeeklyGoal.text(challenge.targetValue, metric: challenge.metric))")
                    .monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            ProgressView(value: min(max(progress / challenge.targetValue, 0), 1))
                .tint(ATHLTHTrainDesign.gold)
            if challenge.isGoalPerMember {
                Text(ATHLTHLocalization.choose(english: "\(finishers) made it", norwegian: "\(finishers) i mål"))
                    .font(.caption2)
            }
        }
        .foregroundStyle(.white)
    }

    private var picture: some View {
        ZStack {
            group.clubTheme.gradient
            ATHLTHArtworkImage(reference: challenge?.imageURL, fallbackAssetName: "ATHLTHTrackTeam")
                .athlthBoundedFill()
            LinearGradient(stops: [
                .init(color: .black.opacity(0.80), location: 0),
                .init(color: .black.opacity(0.52), location: 0.55),
                .init(color: .black.opacity(0.14), location: 1)
            ], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0.20), .clear, .black.opacity(0.50)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }

    private func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value == value.rounded() ? 0 : 1)))
    }
}

extension CommunityGroupChallengeRecord {
    var isGoalPerMember: Bool { goalPerMember == true }

    /// Those who have reached the target alone.
    func finishers(_ workouts: [CommunityGroupChallengeWorkoutRecord]) -> Set<UUID> {
        var totals: [UUID: Double] = [:]
        for row in workouts where row.challengeID == id && row.verificationStatus != "unverified" {
            totals[row.userID, default: 0] += row.contribution
        }
        return Set(totals.filter { $0.value >= targetValue }.keys)
    }

    /// «3 dager igjen», or the day it starts.
    func clubTiming(now: Date = Date(), calendar: Calendar = .current) -> String {
        if startsAt > now {
            return ATHLTHLocalization.choose(english: "Starts ", norwegian: "Starter ")
                + startsAt.formatted(.dateTime.day().month(.abbreviated))
        }
        let days = max(calendar.dateComponents([.day], from: now, to: endsAt).day ?? 0, 0)
        if days == 0 { return ATHLTHLocalization.choose(english: "Last day", norwegian: "Siste dag") }
        return days == 1
            ? ATHLTHLocalization.choose(english: "1 day left", norwegian: "1 dag igjen")
            : ATHLTHLocalization.choose(english: "\(days) days left", norwegian: "\(days) dager igjen")
    }
}

/// Opt-in club records and the most active member month by month.
struct ATHLTHClubRecordsCard: View {
    @ObservedObject var hub: ATHLTHClubHubModel
    let theme: CommunityClubTheme
    let name: (UUID) -> String
    let onSharing: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(ATHLTHLocalization.choose(english: "Club records", norwegian: "Klubbrekorder"))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)

            if hub.records.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Records appear when members choose to share theirs.",
                    norwegian: "Rekorder vises når medlemmer velger å dele sine."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                VStack(spacing: 10) {
                    ForEach(hub.records) { record in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(record.recordKey))
                                    .font(.subheadline)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                Text(name(record.userID))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                            }
                            Spacer()
                            Text(value(record))
                                .font(.system(.title3, design: .serif).weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Toggle(isOn: Binding(get: { hub.sharesRecords }, set: { onSharing($0) })) {
                Text(ATHLTHLocalization.choose(english: "Include my sessions in records",
                                               norwegian: "Ta med mine økter i rekordene"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
            }
            .tint(theme.emerald)

            if !hub.months.isEmpty {
                Divider()
                ATHLTHClubKicker(text: ATHLTHLocalization.choose(english: "Most active of the month",
                                                                 norwegian: "Månedens mest aktive"))
                VStack(spacing: 8) {
                    ForEach(hub.months.prefix(4)) { month in
                        HStack {
                            Text(monthName(month.monthStart))
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            Text(name(month.userID))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Spacer()
                            Text(month.workoutCount == 1
                                 ? ATHLTHLocalization.choose(english: "1 session", norwegian: "1 økt")
                                 : ATHLTHLocalization.choose(english: "\(month.workoutCount) sessions",
                                                             norwegian: "\(month.workoutCount) økter"))
                                .font(.footnote)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func title(_ key: String) -> String {
        switch key {
        case "longest_run": ATHLTHLocalization.choose(english: "Longest run", norwegian: "Lengste løpetur")
        case "longest_ride": ATHLTHLocalization.choose(english: "Longest ride", norwegian: "Lengste sykkeltur")
        case "longest_walk": ATHLTHLocalization.choose(english: "Longest walk", norwegian: "Lengste gåtur")
        case "longest_session": ATHLTHLocalization.choose(english: "Longest session", norwegian: "Lengste økt")
        default: ATHLTHLocalization.choose(english: "Most weight lifted", norwegian: "Mest løftet på en økt")
        }
    }

    private func value(_ record: ATHLTHClubHubModel.Record) -> String {
        switch record.recordKey {
        case "longest_run", "longest_ride", "longest_walk":
            return (record.value / 1_000).formatted(.number.precision(.fractionLength(1))) + " km"
        case "longest_session":
            let minutes = Int(record.value.rounded()) / 60
            return minutes >= 60
                ? "\(minutes / 60) \(ATHLTHLocalization.choose(english: "h", norwegian: "t")) \(minutes % 60) min"
                : "\(minutes) min"
        default:
            return Int(record.value.rounded()).formatted() + " kg"
        }
    }

    private func monthName(_ value: String) -> String {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2,
              let date = Calendar(identifier: .gregorian).date(
                from: DateComponents(year: parts[0], month: parts[1], day: 15)) else { return value }
        return date.formatted(.dateTime.month(.wide)).capitalized
    }
}
