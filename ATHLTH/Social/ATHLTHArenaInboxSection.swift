import SwiftUI

/// Arena invitations stay in the mixed and group inbox views. The private
/// Messages tab is reserved for actual one-to-one conversations.
/// Group series open their group room; duel invites open the series lobby.
struct ATHLTHArenaInboxSection: View {
    @EnvironmentObject private var session: AppSessionStore

    /// Arena entries appear in All or Groups, not private Messages.
    /// Unread and Archive omit entries without a per-message read state.
    let filterKey: String
    let onVisibleCountChanged: (Int) -> Void

    private struct Entry: Identifiable {
        let series: ATHLTHArenaRemoteSeries
        let membership: ATHLTHArenaRemoteMember?
        let isGroup: Bool
        let isReplacement: Bool
        var id: UUID { series.id }
    }

    @State private var entries: [Entry] = []
    @State private var isLoading = false
    @State private var reloadQueued = false
    @State private var error: String?

    private let cloud = ATHLTHArenaCloudService()

    private var visible: [Entry] {
        entries.filter { entry in
            switch filterKey {
            case "all":
                return entry.isReplacement ||
                    entry.membership?.response == "invited" ||
                    entry.membership?.response == "accepted"
            case "direct":
                // Duel invitations are not private chat messages.
                return false
            case "groups":
                return entry.isGroup
            default:
                return false
            }
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 9) {
            if !visible.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    Text(ATHLTHLocalization.choose(
                        english: "ARENA INVITATIONS & GROUPS",
                        norwegian: "ARENA-INVITASJONER OG GRUPPER"
                    ))
                    .font(.caption2.weight(.heavy))
                    .tracking(1)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    Spacer()
                    Button {
                        Task { await reload() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
            }
            ForEach(visible) { entry in
                NavigationLink {
                    if entry.isGroup && entry.membership != nil {
                        ATHLTHArenaGroupChatView(series: entry.series)
                    } else {
                        ATHLTHArenaOnlineDetailView(series: entry.series)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName:
                            entry.isGroup ? "person.3.fill" : "trophy.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 44, height: 44)
                            .background(
                                ATHLTHTheme.accentDeep.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 13)
                            )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.series.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.primaryText)
                                .lineLimit(1)
                            Text(entry.isReplacement
                                ? ATHLTHLocalization.choose(
                                    english: "Replacement proposal — your approval needed",
                                    norwegian: "Forslag om erstatter – ditt svar trengs"
                                  )
                                : entry.membership?.response == "invited"
                                    ? ATHLTHLocalization.choose(
                                        english: "Competition invitation — tap to respond",
                                        norwegian: "Konkurranseinvitasjon – trykk for å svare"
                                      )
                                    : ATHLTHLocalization.choose(
                                        english: "Competition group chat",
                                        norwegian: "Konkurransens gruppechat"
                                      ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    .padding(12)
                    .background(
                        .regularMaterial,
                        in: RoundedRectangle(cornerRadius: 17)
                    )
                }
                .buttonStyle(.plain)
            }
            if let error, filterKey == "groups" {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .task(id: "\(session.profile.userID)|\(filterKey)") {
            onVisibleCountChanged(visible.count)
            guard filterKey == "all" || filterKey == "groups" else { return }
            await reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthCompetitionInvitationConfirmed)) { event in
            guard event.userInfo?["owner"] as? UUID == session.profile.userID,
                  event.userInfo?["kind"] as? String == "arena",
                  let id = event.userInfo?["id"] as? UUID,
                  let response = event.userInfo?["response"] as? String else { return }
            if let index = entries.firstIndex(where: { $0.id == id }),
               let member = entries[index].membership {
                let old = entries[index]
                let confirmed = ATHLTHArenaRemoteMember(slotID: member.slotID, seriesID: member.seriesID,
                    userID: member.userID, response: response, points: member.points, createdAt: member.createdAt)
                entries[index] = Entry(series: old.series, membership: confirmed,
                    isGroup: old.isGroup, isReplacement: old.isReplacement)
            }
            Task { await reload() }
        }
        .onChange(of: visible.count) { _, next in
            onVisibleCountChanged(next)
        }
    }

    @MainActor
    private func reload() async {
        guard !isLoading else { reloadQueued = true; return }
        isLoading = true
        defer {
            isLoading = false
            if reloadQueued {
                reloadQueued = false
                Task { await reload() }
            }
        }
        let owner = session.profile.userID
        do {
            let series = try await cloud.loadSeries()
            var next: [Entry] = []
            for item in series {
                let members = try await cloud.loadMembers(seriesID: item.id)
                let mine = members.first(where: {
                    $0.userID == session.profile.userID
                })
                var nominated = false
                if mine == nil {
                    let proposals = try await cloud.loadReplacements(seriesID: item.id)
                    nominated = proposals.contains {
                        $0.nomineeID == session.profile.userID &&
                        $0.status == "pending"
                    }
                }
                guard mine != nil || nominated else { continue }
                let group = members.count > 2
                next.append(Entry(
                    series: item,
                    membership: mine,
                    isGroup: group,
                    isReplacement: nominated
                ))
            }
            guard !Task.isCancelled, session.profile.userID == owner, !reloadQueued else { return }
            entries = next
            onVisibleCountChanged(visible.count)
            error = nil
        } catch { self.error = error.localizedDescription
        }
    }
}
