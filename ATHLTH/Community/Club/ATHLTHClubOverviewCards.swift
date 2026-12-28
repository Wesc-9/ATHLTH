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

/// The three shortcuts for those who run the club.
struct ATHLTHClubAdminTiles: View {
    let theme: CommunityClubTheme
    let onSession: (() -> Void)?
    let onCompetition: (() -> Void)?
    let onChallengeClub: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            if let onSession {
                tile(ATHLTHLocalization.choose(english: "Plan group session", norwegian: "Planlegg fellesøkt"),
                     symbol: "calendar.badge.plus", filled: false, action: onSession)
            }
            if let onCompetition {
                tile(ATHLTHLocalization.choose(english: "Internal competition", norwegian: "Intern konkurranse"),
                     symbol: "trophy", filled: false, action: onCompetition)
            }
            if let onChallengeClub {
                tile(ATHLTHLocalization.choose(english: "Challenge another club", norwegian: "Utfordre en annen klubb"),
                     symbol: "shield.lefthalf.filled", filled: true, action: onChallengeClub)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ title: String, symbol: String, filled: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: symbol).font(.title3)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(filled ? theme.cardInk : ATHLTHPlanDesign.ink)
            .padding(13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(filled ? theme.cardFill : ATHLTHPlanDesign.surface, in: .rect(cornerRadius: 20))
            .shadow(color: theme.forest.opacity(0.07), radius: 10, y: 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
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

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(profiles.prefix(limit)), id: \.userID) { profile in
                CommunityGroupProfileAvatar(profile: profile, size: size)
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
        .background(theme.cardFill, in: .rect(cornerRadius: 24))
        .shadow(color: theme.forest.opacity(0.18), radius: 14, y: 6)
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
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(theme.cardSecondaryInk)
                    .frame(width: 38, height: 38)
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

/// Progress towards the club's featured or next challenge.
struct ATHLTHClubChallengeProgressCard: View {
    let group: CommunityGroupRecord
    let challenge: CommunityGroupChallengeRecord
    let progress: Double

    private var theme: CommunityClubTheme { group.clubTheme }

    var body: some View {
        NavigationLink {
            CommunityGroupChallengeDetailView(group: group, challenge: challenge)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ATHLTHClubKicker(text: challenge.challengeKind == "weekly"
                        ? ATHLTHLocalization.choose(english: "Weekly challenge", norwegian: "Ukens utfordring")
                        : ATHLTHLocalization.choose(english: "Club challenge", norwegian: "Klubbutfordring"))
                    Spacer()
                    Text(timing)
                        .font(.footnote)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(challenge.title)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    if challenge.targetValue > 0 && challenge.metric != .fastestTime {
                        Text("\(Text(amount(progress)).font(.system(.title3, design: .serif).weight(.semibold))) / \(amount(challenge.targetValue))")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                if challenge.targetValue > 0 && challenge.metric != .fastestTime {
                    Capsule().fill(theme.mint)
                        .overlay(alignment: .leading) {
                            GeometryReader { size in
                                Capsule().fill(theme.gradient)
                                    .frame(width: size.size.width * min(max(progress / challenge.targetValue, 0), 1))
                            }
                        }
                        .frame(height: 7)
                        .accessibilityHidden(true)
                }
            }
            .padding(16)
            .athlthPlanCard(radius: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var timing: String {
        let now = Date()
        if challenge.startsAt > now {
            return ATHLTHLocalization.choose(english: "Starts ", norwegian: "Starter ")
                + challenge.startsAt.formatted(.dateTime.day().month(.abbreviated))
        }
        let days = max(Calendar.current.dateComponents([.day], from: now, to: challenge.endsAt).day ?? 0, 0)
        if days == 0 { return ATHLTHLocalization.choose(english: "Last day", norwegian: "Siste dag") }
        return days == 1
            ? ATHLTHLocalization.choose(english: "1 day left", norwegian: "1 dag igjen")
            : ATHLTHLocalization.choose(english: "\(days) days left", norwegian: "\(days) dager igjen")
    }

    private func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value == value.rounded() ? 0 : 1)))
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
