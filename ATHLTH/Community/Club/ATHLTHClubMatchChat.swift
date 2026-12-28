import Supabase
import SwiftUI

/// One message in a team's chat for one match.
struct ATHLTHClubMatchMessage: Decodable, Identifiable, Equatable {
    let id: UUID
    let clubID: UUID
    let senderID: UUID
    let body: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body
        case clubID = "club_id"
        case senderID = "sender_id"
        case createdAt = "created_at"
    }
}

@MainActor
final class ATHLTHClubMatchChatModel: ObservableObject {
    @Published private(set) var messages: [ATHLTHClubMatchMessage] = []
    @Published private(set) var loaded = false
    @Published private(set) var sending = false
    @Published var failure: String?

    private struct NewMessage: Encodable {
        let match_id: UUID
        let club_id: UUID
        let body: String
    }

    func load(matchID: UUID, clubID: UUID) async {
        do {
            let rows: [ATHLTHClubMatchMessage] = try await SupabaseEnvironment.client
                .from("arena_club_match_messages")
                .select("id,club_id,sender_id,body,created_at")
                .eq("match_id", value: matchID)
                .eq("club_id", value: clubID)
                .order("created_at", ascending: false)
                .limit(100)
                .execute().value
            let ordered = Array(rows.reversed())
            if messages != ordered { messages = ordered }
            loaded = true
        } catch {
            // Keep what is already shown.
        }
    }

    /// True when the message was stored, so the text field can be cleared.
    func send(_ text: String, matchID: UUID, clubID: UUID) async -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !sending else { return false }
        sending = true
        defer { sending = false }
        failure = nil
        do {
            try await SupabaseEnvironment.client
                .from("arena_club_match_messages")
                .insert(NewMessage(match_id: matchID, club_id: clubID, body: String(clean.prefix(500))))
                .execute()
            await load(matchID: matchID, clubID: clubID)
            return true
        } catch {
            failure = ATHLTHLocalization.choose(english: "Could not send the message. Try again.",
                                                norwegian: "Kunne ikke sende meldingen. Prøv igjen.")
            return false
        }
    }

    func delete(_ message: ATHLTHClubMatchMessage) async {
        failure = nil
        do {
            try await SupabaseEnvironment.client
                .from("arena_club_match_messages")
                .delete()
                .eq("id", value: message.id)
                .execute()
            messages.removeAll { $0.id == message.id }
        } catch {
            failure = ATHLTHLocalization.choose(english: "Could not delete the message.",
                                                norwegian: "Kunne ikke slette meldingen.")
        }
    }
}

/// The lobby card: the latest messages and a way into the whole chat.
struct ATHLTHClubTeamChatCard: View {
    let matchID: UUID
    let team: ATHLTHClubLobby.Team
    /// Changes when the lobby hears that something happened.
    let revision: UUID

    @EnvironmentObject private var groups: CommunityGroupStore
    @StateObject private var model = ATHLTHClubMatchChatModel()

    var body: some View {
        NavigationLink {
            ATHLTHClubTeamChatView(matchID: matchID, team: team)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(ATHLTHLocalization.choose(english: "Team chat", norwegian: "Lagprat"),
                          systemImage: "bubble.left.and.bubble.right.fill")
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Text(ATHLTHLocalization.choose(english: "Only \(team.name) can read it.",
                                               norwegian: "Kun \(team.name) kan lese den."))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                ForEach(model.messages.suffix(2)) { message in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ATHLTHClubTeamChatView.name(of: message.senderID, in: groups))
                            .font(.subheadline.weight(.semibold))
                        Text(message.body)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard(radius: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .task(id: revision) {
            if groups.membersByGroup[team.clubID] == nil {
                await groups.loadGroupContent(team.clubID)
            }
            await model.load(matchID: matchID, clubID: team.clubID)
        }
    }
}

struct ATHLTHClubTeamChatView: View {
    let matchID: UUID
    let team: ATHLTHClubLobby.Team

    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = ATHLTHClubMatchChatModel()
    @State private var draft = ""
    @State private var deleting: ATHLTHClubMatchMessage?
    @State private var reportTarget: ATHLTHContentReportTarget?
    @State private var signalRevision = UUID()

    static func name(of userID: UUID, in groups: CommunityGroupStore) -> String {
        groups.profileCard(for: userID)?.resolvedName
            ?? ATHLTHLocalization.choose(english: "Club member", norwegian: "Klubbmedlem")
    }

    private var canModerate: Bool {
        guard let group = groups.group(for: team.clubID) else { return false }
        return groups.canManage(group)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if model.loaded && model.messages.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(english: "No messages yet", norwegian: "Ingen meldinger ennå"),
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(ATHLTHLocalization.choose(
                            english: "Agree on who does what before the match.",
                            norwegian: "Avtal hvem som gjør hva før kampen."))
                    )
                    .padding(.top, 60)
                } else if !model.loaded {
                    ProgressView().padding(.top, 60)
                }
                ForEach(model.messages) { message in
                    row(message)
                }
            }
            .padding(14)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .background(ATHLTHPlanDesign.canvas)
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle(team.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .athlthContentReporting($reportTarget)
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Delete the message?", norwegian: "Slette meldingen?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { message in
            Button(ATHLTHLocalization.choose(english: "Delete", norwegian: "Slett"), role: .destructive) {
                Task { await model.delete(message) }
            }
        }
        .modifier(ClubSignalObserver(scope: matchID,
                                     owner: session.signedIn ? session.profile.userID : nil,
                                     revision: $signalRevision))
        .task(id: "\(signalRevision)-\(scenePhase)") {
            guard scenePhase == .active, session.signedIn else { return }
            if groups.membersByGroup[team.clubID] == nil {
                await groups.loadGroupContent(team.clubID)
            }
            while !Task.isCancelled {
                await model.load(matchID: matchID, clubID: team.clubID)
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
    }

    private func row(_ message: ATHLTHClubMatchMessage) -> some View {
        let mine = message.senderID == session.profile.userID
        return VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            if !mine {
                Text(Self.name(of: message.senderID, in: groups))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Text(message.body)
                .font(.body)
                .foregroundStyle(mine ? Color.white : ATHLTHPlanDesign.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(mine ? CommunityClubTheme.midnight.forest : ATHLTHPlanDesign.surface,
                            in: .rect(cornerRadius: 18))
                .contextMenu {
                    if mine || canModerate {
                        Button(ATHLTHLocalization.choose(english: "Delete", norwegian: "Slett"),
                               systemImage: "trash", role: .destructive) {
                            deleting = message
                        }
                    }
                    if !mine {
                        Button(ATHLTHLocalization.choose(english: "Report", norwegian: "Rapporter"),
                               systemImage: "flag") {
                            reportTarget = .init(groupID: team.clubID, kind: .matchMessage,
                                                 contentID: message.id)
                        }
                    }
                }
            Text(message.createdAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(mine ? .leading : .trailing, 44)
        .accessibilityElement(children: .combine)
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if let failure = model.failure {
                Text(failure).font(.footnote).foregroundStyle(.red)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(ATHLTHLocalization.choose(english: "Write to the team", norwegian: "Skriv til laget"),
                          text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(ATHLTHPlanDesign.surface, in: .rect(cornerRadius: 22))
                Button {
                    let text = draft
                    Task {
                        if await model.send(text, matchID: matchID, clubID: team.clubID) { draft = "" }
                    }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(CommunityClubTheme.midnight.forest, in: Circle())
                }
                .disabled(model.sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Send", norwegian: "Send"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }
}
