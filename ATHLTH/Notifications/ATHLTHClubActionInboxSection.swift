import SwiftUI
import Supabase

/// Current club actions, not a second persistent notification database.
/// Every row links to the authoritative event or round and disappears when
/// the action is no longer current. Fetches only while the inbox is visible.
struct ATHLTHClubActionInboxSection: View {
    let refreshVersion: Int
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var rows: [Action] = []
    @State private var owner: UUID?
    @State private var failed = false

    private struct Roster: Decodable {
        let match_id: UUID
        let club_id: UUID
        let response: String
    }
    private struct Action: Identifiable {
        let id: String
        let title: String
        let detail: String
        let date: Date
        let icon: String
        let round: ATHLTHClubMatchProposal?
        let event: CommunityGroupEventRecord?
        let club: CommunityGroupRecord?
    }
    private var requestKey: String {
        session.profile.userID.uuidString + "|" + String(refreshVersion) + "|" +
            groups.joinedGroupIDs.map(\.uuidString).sorted().joined(separator: ",")
    }
    var body: some View {
        Group {
            if session.signedIn, owner == session.profile.userID, !rows.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("KLUBB · AKTUELT", systemImage: "person.3.fill")
                        .font(.caption.weight(.semibold)).tracking(0.8)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    ForEach(rows) { row in
                        if let round = row.round {
                            NavigationLink {
                                ATHLTHClubMatchLobbyView(proposal: round)
                            } label: { actionRow(row) }
                                .buttonStyle(.plain)
                        } else if let event = row.event, let club = row.club {
                            NavigationLink {
                                CommunityGroupEventDetailView(group: club, event: event)
                            } label: { actionRow(row) }
                                .buttonStyle(.plain)
                        } else if let club = row.club {
                            NavigationLink {
                                ATHLTHClubMatchHubView(initialClubID: club.id)
                            } label: { actionRow(row) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            } else if failed, session.signedIn, owner == session.profile.userID {
                Button {
                    Task { await reload() }
                } label: {
                    Label("Kunne ikke hente klubboppgaver · Prøv igjen", systemImage: "arrow.clockwise")
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.accentInk)
                }.buttonStyle(.plain)
            }
        }
        .task(id: requestKey) { await reload() }
        .onChange(of: session.profile.userID) { _, _ in rows = []; owner = nil; failed = false }
    }

    private func actionRow(_ row: Action) -> some View {
        HStack(spacing: 11) {
            Image(systemName: row.icon).font(.title3)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 40,height: 40)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading,spacing: 4) {
                Text(row.title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                Text(row.detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Text(row.date.formatted(date: .abbreviated,time: .shortened))
                    .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(12).frame(minHeight: 44).athlthPlanCard()
    }

    @MainActor private func reload() async {
        let key = requestKey
        let user = session.profile.userID
        rows = []; owner = user; failed = false
        guard session.signedIn else { return }
        let clubs = groups.groups.filter { groups.isMember(of: $0) || groups.canManage($0) }
        let ids = clubs.map { $0.id.uuidString }
        guard !ids.isEmpty else { return }
        let now = Date()
        let cutoff = now.addingTimeInterval(7 * 86400)
        // Format on the main actor before spawning concurrent queries.
        let iso = ISO8601DateFormatter()
        let nowISO = iso.string(from: now)
        let cutoffISO = iso.string(from: cutoff)
        let filter = ids.joined(separator: ",")
        do {
            async let proposals: [ATHLTHClubMatchProposal] = SupabaseEnvironment.client
                .from("arena_club_match_proposals").select(ATHLTHClubMatchProposal.selectionColumns)
                .or("challenger_club_id.in.(\(filter)),opponent_club_id.in.(\(filter))")
                .in("status", values: ["pending", "accepted"])
                .gte("ends_at", value: nowISO)
                .order("starts_at").limit(80).execute().value
            async let roster: [Roster] = SupabaseEnvironment.client
                .from("arena_club_match_roster").select("match_id,club_id,response")
                .eq("user_id",value: user).in("response",values: ["invited","accepted"])
                .limit(500).execute().value
            async let events: [CommunityGroupEventRecord] = SupabaseEnvironment.client
                .from("community_group_events").select().in("group_id",values: ids)
                .in("status",values: ["upcoming","live"])
                .gte("starts_at",value: nowISO)
                .lte("starts_at",value: cutoffISO)
                .order("starts_at").limit(80).execute().value
            async let responses: [CommunityGroupEventRSVPRecord] = SupabaseEnvironment.client
                .from("community_group_event_rsvps").select().eq("user_id",value: user)
                .in("group_id",values: ids).limit(500).execute().value
            let (rounds, myRoster, sessions, myResponses) = try await (proposals, roster, events, responses)
            guard !Task.isCancelled, key == requestKey, user == session.profile.userID else { return }
            var next: [Action] = []
            var proposalsSeen = Set<UUID>()
            for round in rounds where !["cancelled","completed"].contains(round.scheduleState ?? "") {
                let own = myRoster.first { $0.match_id == round.id }
                if round.status == "pending",
                   round.registrationCloses > now,
                   let club = clubs.first(where: { $0.id == round.opponentClubID && groups.canManage($0) }),
                   proposalsSeen.insert(round.seriesID ?? round.id).inserted {
                    next.append(Action(id: "proposal-\(round.seriesID ?? round.id)", title: ATHLTHLocalization.choose(english: "New club match", norwegian: "Nytt klubboppgjør"),
                        detail: round.seriesTitle ?? round.title, date: round.registrationCloses,
                        icon: "envelope.badge", round: nil, event: nil, club: club))
                    continue
                }
                guard round.status == "accepted" else { continue }
                let localClubs = clubs.filter { $0.id == round.challengerClubID || $0.id == round.opponentClubID }
                if own?.response == "invited", round.lineupCloses > now {
                    next.append(Action(id: "roster-\(round.id)", title: ATHLTHLocalization.choose(english: "You have been picked for the team", norwegian: "Du er tatt ut til laget"),
                        detail: round.title + ATHLTHLocalization.choose(english: " · Respond to your spot", norwegian: " · Svar på lagplassen"), date: round.lineupCloses,
                        icon: "person.badge.plus", round: round,event:nil,club:nil))
                } else if own?.response == "accepted", round.startsAt >= now, round.startsAt <= cutoff {
                    next.append(Action(id: "start-\(round.id)", title: ATHLTHLocalization.choose(english: "Confirmed club competition", norwegian: "Bekreftet klubbkonkurranse"),
                        detail: round.title, date: round.startsAt, icon: "flag.checkered",round:round,event:nil,club:nil))
                } else if localClubs.contains(where: { groups.canManage($0) }),
                          round.lineupCloses > now, round.lineupCloses <= cutoff {
                    next.append(Action(id: "lineup-\(round.id)",title:ATHLTHLocalization.choose(english: "Lineup deadline", norwegian: "Lagfrist"),detail:round.title,
                        date:round.lineupCloses,icon:"person.3",round:round,event:nil,club:nil))
                } else if own == nil, round.registrationCloses > now, round.registrationCloses <= cutoff {
                    next.append(Action(id:"registration-\(round.id)",title:ATHLTHLocalization.choose(english: "Registration deadline", norwegian: "Påmeldingsfrist"),
                        detail:round.title + ATHLTHLocalization.choose(english: " · Mark yourself available", norwegian: " · Meld deg tilgjengelig"),date:round.registrationCloses,
                        icon:"calendar.badge.clock",round:round,event:nil,club:nil))
                }
            }
            for event in sessions {
                guard let club = clubs.first(where: { $0.id == event.groupID }) else { continue }
                let rsvp = myResponses.first(where: { $0.eventID == event.id })?.status
                guard rsvp == nil || rsvp == "maybe" || rsvp == "going" || event.creatorID == user else { continue }
                let confirmed = rsvp == "going" || event.creatorID == user
                next.append(Action(id:"club-event-\(event.id)",title:confirmed ? ATHLTHLocalization.choose(english: "Upcoming shared workout", norwegian: "Kommende fellesøkt") : ATHLTHLocalization.choose(english: "Shared workout · respond to attend", norwegian: "Fellesøkt · svar på deltakelse"),
                    detail:club.name + " · " + event.title,date:event.startsAt,icon:"calendar",round:nil,event:event,club:club))
            }
            rows = Array(next.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }.prefix(12))
        } catch {
            if !Task.isCancelled, key == requestKey, user == session.profile.userID { failed = true }
        }
    }
}
