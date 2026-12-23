import SwiftUI

/// Tournament conversations share their real tournament ID and existing
/// authenticated lobby messages. Nothing creates a second chat room.
struct ATHLTHTournamentInboxSection: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore

    let filterKey: String
    let onVisibleCountChanged: (Int) -> Void

    @State private var tournaments: [ATHLTHTournamentRemote] = []
    @State private var pendingIDs: Set<UUID> = []
    @State private var recentText: [UUID: String] = [:]
    @State private var loading = false
    @State private var reloadQueued = false
    @State private var error: String?

    private let cloud = ATHLTHTournamentCloudService()

    private var visible: [ATHLTHTournamentRemote] {
        guard ["all", "groups"].contains(filterKey) else { return [] }
        return tournaments.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 9) {
            if !visible.isEmpty {
                HStack {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    Text("KONKURRANSECHATT")
                        .font(.caption2.weight(.heavy))
                        .tracking(1)
                    Spacer()
                    Text("\(visible.count)")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(ATHLTHTheme.mutedText)
            }

            ForEach(visible) { tournament in
                NavigationLink {
                    ATHLTHTournamentGroupConversationView(
                        tournament: tournament
                    )
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.3.fill")
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHTheme.accentDeep.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tournament.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.primaryText)
                            Text(pendingIDs.contains(tournament.id)
                                 ? ATHLTHLocalization.choose(english: "Invitation · ", norwegian: "Invitasjon · ") + tournament.selectedBranchesLabel
                                 : recentText[tournament.id] ??
                                   ATHLTHLocalization.choose(english: "Competition chat · \(tournament.displayFormatTitle)", norwegian: "Konkurransechat · \(tournament.displayFormatTitle)"))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    .padding(12)
                    .background(.regularMaterial,
                                in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
            }

            if let error, filterKey == "groups" {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: scenePhase == .active ? "\(session.profile.userID)|\(filterKey)" : nil) {
            guard scenePhase == .active else { return }
            onVisibleCountChanged(visible.count)
            guard filterKey == "all" || filterKey == "groups" else { return }
            await reload()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { break }
                guard !Task.isCancelled else { break }
                await reload()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthCompetitionInvitationConfirmed)) { event in
            guard event.userInfo?["owner"] as? UUID == session.profile.userID,
                  event.userInfo?["kind"] as? String == "tournament",
                  let id = event.userInfo?["id"] as? UUID else { return }
            pendingIDs.remove(id)
            if event.userInfo?["response"] as? String == "declined" {
                tournaments.removeAll { $0.id == id }
            }
            Task { await reload() }
        }
        .onChange(of: visible.count) { _, value in
            onVisibleCountChanged(value)
        }
    }

    @MainActor
    private func reload() async {
        guard !loading else { reloadQueued = true; return }
        loading = true
        defer {
            loading = false
            if reloadQueued {
                reloadQueued = false
                Task { await reload() }
            }
        }
        let owner = session.profile.userID
        do {
            async let tournamentRecords = cloud.visibleTournaments()
            async let memberIDs = cloud.conversationTournamentIDs(
                userID: session.profile.userID
            )
            async let invitationIDs = cloud.pendingInvitationIDs(
                userID: session.profile.userID
            )
            let (items, mine, pending) = try await (
                tournamentRecords, memberIDs, invitationIDs
            )
            guard !Task.isCancelled, session.profile.userID == owner, !reloadQueued else { return }
            tournaments = items.filter {
                mine.contains($0.id) &&
                [.league, .groups, .cup].contains($0.format) &&
                $0.status != "cancelled"
            }
            pendingIDs = pending
            let preview = try await cloud.tournamentMessagePreviews(
                ids: tournaments.map(\.id)
            )
            guard !Task.isCancelled, session.profile.userID == owner, !reloadQueued else { return }
            recentText = preview
            error = nil
        } catch {
            self.error = error.localizedDescription
            // Keep the last confirmed inbox state during transient failures.
        }
    }
}
