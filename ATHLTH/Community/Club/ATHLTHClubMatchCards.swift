import Supabase
import SwiftUI

enum ATHLTHClubMatchText {
    static func ready(_ count: Int) -> String {
        count == 1
            ? ATHLTHLocalization.choose(english: "1 ready", norwegian: "1 klar")
            : ATHLTHLocalization.choose(english: "\(count) ready", norwegian: "\(count) klare")
    }

    static func period(_ proposal: ATHLTHClubMatchProposal) -> String {
        let start = proposal.startsAt
        let end = max(proposal.endsAt, start.addingTimeInterval(1))
        return (start..<end).formatted(.interval.day().month(.abbreviated))
    }

    /// «4 d 5 t», «3 t 20 min» or «12 min».
    static func remaining(until date: Date, from now: Date) -> String {
        let seconds = max(Int(date.timeIntervalSince(now)), 0)
        let hour = ATHLTHLocalization.choose(english: "h", norwegian: "t")
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        if days > 0 { return "\(days) d \(hours) \(hour)" }
        if hours > 0 { return "\(hours) \(hour) \(minutes) min" }
        return "\(max(minutes, 1)) min"
    }
}

struct ATHLTHClubCountdownPill: View {
    let proposal: ATHLTHClubMatchProposal

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Text(label(context.date))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(CommunityClubTheme.midnight.forest)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(CommunityClubTheme.midnight.highlight, in: Capsule())
        }
    }

    private func label(_ now: Date) -> String {
        if proposal.registrationCloses > now {
            return ATHLTHLocalization.choose(english: "Sign-up closes in ", norwegian: "Påmeldingen stenger om ")
                + ATHLTHClubMatchText.remaining(until: proposal.registrationCloses, from: now)
        }
        if proposal.startsAt > now {
            return ATHLTHLocalization.choose(english: "Starts in ", norwegian: "Starter om ")
                + ATHLTHClubMatchText.remaining(until: proposal.startsAt, from: now)
        }
        if proposal.endsAt > now {
            return ATHLTHLocalization.choose(english: "Live · ", norwegian: "Pågår · ")
                + ATHLTHClubMatchText.remaining(until: proposal.endsAt, from: now)
                + ATHLTHLocalization.choose(english: " left", norwegian: " igjen")
        }
        return ATHLTHLocalization.choose(english: "Finished", norwegian: "Ferdig")
    }
}

struct ATHLTHClubVersusRow: View {
    struct Side {
        let name: String
        let imageURL: String?
        let themeKey: String?
        let readyCount: Int?
    }

    let left: Side
    let right: Side

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            column(left)
            Text(ATHLTHLocalization.choose(english: "vs", norwegian: "mot"))
                .font(.system(.title, design: .serif).weight(.semibold))
                .foregroundStyle(CommunityClubTheme.midnight.highlight)
                .padding(.top, 18)
            column(right)
        }
    }

    private func column(_ side: Side) -> some View {
        VStack(spacing: 6) {
            ATHLTHClubCrest(imageURL: side.imageURL, themeKey: side.themeKey, size: 70)
            Text(side.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let count = side.readyCount {
                Text(ATHLTHClubMatchText.ready(count))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.66))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHClubPlayerAvatar: View {
    let player: ATHLTHClubLobby.Player
    var size: CGFloat = 38

    var body: some View {
        Group {
            if let value = player.avatarURL, let url = URL(string: value) {
                ATHLTHStorageImage(url: url, maxPixelSize: Int(size * 3)) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: initial
                    }
                }
            } else {
                initial
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    private var initial: some View {
        Text(String(player.displayName.trimmingCharacters(in: CharacterSet(charactersIn: "@")).prefix(1)).uppercased())
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CommunityClubTheme.midnight.leaf)
    }
}

/// The large «Klubb mot klubb» cell on the clubs start page. Swipe between
/// matches when there is more than one.
struct ATHLTHClubMatchSpotlight: View {
    /// The viewer's clubs.
    let clubIDs: [UUID]
    /// Bumped by pull-to-refresh.
    var revision = 0

    @EnvironmentObject private var session: AppSessionStore
    @State private var items: [Item] = []
    @State private var page: UUID?

    private struct Item: Identifiable {
        let proposal: ATHLTHClubMatchProposal
        let lobby: ATHLTHClubLobby?
        var id: UUID { proposal.id }
    }

    var body: some View {
        VStack(spacing: 10) {
            if !items.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(items) { item in
                            NavigationLink {
                                ATHLTHClubMatchLobbyView(proposal: item.proposal)
                            } label: {
                                card(item)
                            }
                            .buttonStyle(.plain)
                            .containerRelativeFrame(.horizontal, count: 1, spacing: 12)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $page)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()

                if items.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(items) { item in
                            Capsule()
                                .fill(ATHLTHPlanDesign.ink.opacity(item.id == (page ?? items.first?.id) ? 0.85 : 0.18))
                                .frame(width: item.id == (page ?? items.first?.id) ? 18 : 6, height: 6)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.bottom, items.isEmpty ? 0 : 16)
        .task(id: "\(session.profile.userID)-\(clubIDs)-\(revision)") { await load() }
    }

    private func card(_ item: Item) -> some View {
        let theme = CommunityClubTheme.midnight
        let proposal = item.proposal
        let teams = item.lobby?.teams ?? []
        func side(_ id: UUID, _ name: String) -> ATHLTHClubVersusRow.Side {
            let team = teams.first { $0.clubID == id }
            return .init(name: name, imageURL: team?.imageURL, themeKey: team?.themeKey,
                         readyCount: team?.readyCount)
        }
        let own = teams.filter(\.own)
        let signedUp = own.contains(where: \.viewerReady)
        let ready = own.flatMap(\.ready)
        let open = proposal.registrationCloses > Date()

        return VStack(spacing: 16) {
            HStack {
                ATHLTHClubKicker(text: ATHLTHLocalization.choose(english: "Club vs club", norwegian: "Klubb mot klubb"),
                                 color: theme.cardSecondaryInk)
                Spacer(minLength: 6)
                ATHLTHClubCountdownPill(proposal: proposal)
            }
            ATHLTHClubVersusRow(left: side(proposal.challengerClubID, proposal.challengerName),
                                right: side(proposal.opponentClubID, proposal.opponentName))
            Text(proposal.seriesTitle ?? proposal.title)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
            HStack(alignment: .top) {
                column(ATHLTHLocalization.choose(english: "Sign-up", norwegian: "Påmelding"),
                       proposal.registrationCloses.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                column(ATHLTHLocalization.choose(english: "Teams", norwegian: "Lag"),
                       "\(proposal.teamSize) \(ATHLTHLocalization.choose(english: "v", norwegian: "mot")) \(proposal.teamSize)")
                column(ATHLTHLocalization.choose(english: "Period", norwegian: "Periode"),
                       ATHLTHClubMatchText.period(proposal))
            }
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
            HStack {
                HStack(spacing: -9) {
                    ForEach(Array(ready.prefix(5))) { player in
                        ATHLTHClubPlayerAvatar(player: player, size: 30)
                            .overlay { Circle().strokeBorder(theme.forest, lineWidth: 2) }
                    }
                }
                Spacer(minLength: 8)
                Text(signedUp
                     ? ATHLTHLocalization.choose(english: "Signed up ✓", norwegian: "Påmeldt ✓")
                     : open
                        ? ATHLTHLocalization.choose(english: "Sign me up", norwegian: "Meld meg på")
                        : ATHLTHLocalization.choose(english: "See the teams", norwegian: "Se lagene"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(signedUp ? Color.white : theme.forest)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .background(signedUp ? Color.white.opacity(0.14) : Color.white, in: Capsule())
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [theme.leaf, theme.forest, theme.forest],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 28)
        )
        .shadow(color: theme.forest.opacity(0.22), radius: 14, y: 7)
        .contentShape(.rect(cornerRadius: 28))
    }

    private func column(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            ATHLTHClubKicker(text: title, color: .white.opacity(0.55))
            Text(value)
                .font(.system(.subheadline, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        guard session.signedIn, !clubIDs.isEmpty else { items = []; return }
        let list = clubIDs.map(\.uuidString).joined(separator: ",")
        do {
            let proposals: [ATHLTHClubMatchProposal] = try await SupabaseEnvironment.client
                .from("arena_club_match_proposals")
                .select(ATHLTHClubMatchProposal.selectionColumns)
                .or("challenger_club_id.in.(\(list)),opponent_club_id.in.(\(list))")
                .eq("status", value: "accepted")
                .gt("ends_at", value: ISO8601DateFormatter().string(from: Date()))
                .order("starts_at", ascending: true)
                .limit(20)
                .execute().value
            var seenSeries: Set<UUID> = []
            var loaded: [Item] = []
            for proposal in proposals where proposal.scheduleState != "cancelled" {
                // A series shows its next round only.
                if let series = proposal.seriesID, !seenSeries.insert(series).inserted { continue }
                let lobby = try? await ATHLTHClubLobby.load(proposal.id)
                loaded.append(Item(proposal: proposal, lobby: lobby))
                if loaded.count == 5 { break }
            }
            guard !Task.isCancelled else { return }
            items = loaded
        } catch {
            // Keep what is already shown; the page still works without it.
        }
    }
}
