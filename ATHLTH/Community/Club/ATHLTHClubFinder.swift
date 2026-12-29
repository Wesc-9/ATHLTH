import Supabase
import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

extension CommunityGroupRecord {
    /// «Privat klubb · Oslo» in lists where any club can turn up.
    var placeLine: String {
        let place = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        return [visibility == "private" ? tr("Private club", "Privat klubb") : "", place]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Find a club and open it to join. For someone without a club of their own.
struct ATHLTHClubFinderView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var search = ""
    @State private var searching = false

    private var clubs: [CommunityGroupRecord] {
        let mine = groups.groups.filter { groups.isMember(of: $0) || groups.isOwner(of: $0) }
        return ATHLTHClubHubPolicy.discovery(groups.groups + groups.searchResults, excluded: Set(mine.map(\.id)),
                                             query: search, place: "", interest: .all)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ATHLTHLibrarySearchField(text: $search, englishPlaceholder: "Club or place",
                                             norwegianPlaceholder: "Klubb eller sted")
                    if searching { ProgressView().frame(maxWidth: .infinity) }
                    let found = clubs
                    ForEach(found) { club in
                        NavigationLink { CommunityGroupDetailView(group: club) } label: { row(club) }
                            .buttonStyle(.plain)
                    }
                    if found.isEmpty && !searching {
                        ContentUnavailableView(
                            search.isEmpty ? tr("Find a club", "Finn en klubb") : tr("No clubs found", "Fant ingen klubber"),
                            systemImage: "shield",
                            description: Text(tr("Search by club name or place.", "Søk på klubbnavn eller sted."))
                        )
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Find a club", "Finn en klubb"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
        }
        .task(id: search) {
            guard search.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else { searching = false; return }
            searching = true
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            await groups.search(search)
            if !Task.isCancelled { searching = false }
        }
    }

    private func row(_ club: CommunityGroupRecord) -> some View {
        let joining: String
        switch club.joinMode {
        case "open": joining = tr("Anyone can join", "Alle kan bli med")
        case "approval": joining = tr("Needs approval", "Krever godkjenning")
        default: joining = tr("Invitation only", "Kun invitasjon")
        }
        return HStack(spacing: 12) {
            ATHLTHClubCrest(imageURL: club.imageURL, themeKey: club.themeKey, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(club.name)
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if !club.placeLine.isEmpty {
                    Text(club.placeLine).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Text(joining).font(.caption.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(12)
        .athlthPlanCard(radius: 20)
        .contentShape(.rect)
    }
}

/// Who is in a club, for someone outside it. Only what the club shows.
struct ATHLTHClubVisibleMembers: View {
    let group: CommunityGroupRecord

    struct Answer: Decodable, Equatable {
        struct Member: Decodable, Equatable {
            let user_id: UUID
            let role: String
        }
        let visible: Bool
        var count: Int?
        var members: [Member]?
    }

    @State private var answer: Answer?
    @State private var profiles: [UUID: SocialProfileCard] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let answer, answer.visible {
                Text(answer.count == 1 ? tr("1 member", "1 medlem")
                     : tr("\(answer.count ?? 0) members", "\(answer.count ?? 0) medlemmer"))
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                LazyVStack(spacing: 10) {
                    ForEach(answer.members ?? [], id: \.user_id) { member in
                        if let profile = profiles[member.user_id] {
                            ATHLTHPersonCard(profile: profile, showsChevron: true) {
                                Text(ATHLTHClubMemberRole.title(member.role))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPersonCardStyle.champagne)
                            } actions: { EmptyView() }
                        }
                    }
                }
            } else if answer != nil && group.visibility == "private" {
                Label(tr("Only members see who is in the club.", "Bare medlemmer ser hvem som er med i klubben."),
                      systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: group.id) { await load() }
    }

    private func load() async {
        struct Params: Encodable { let p_club: UUID }
        let client = SupabaseEnvironment.client
        let result: Answer? = try? await client
            .rpc("club_visible_members", params: Params(p_club: group.id)).execute().value
        guard let result, !Task.isCancelled else { return }
        let ids = (result.members ?? []).map(\.user_id)
        if !ids.isEmpty {
            let cards: [SocialProfileCard]? = try? await client.from("social_profile_cards").select()
                .in("user_id", values: ids.map(\.uuidString)).execute().value
            guard !Task.isCancelled else { return }
            profiles = Dictionary((cards ?? []).map { ($0.userID, $0) }, uniquingKeysWith: { first, _ in first })
        }
        answer = result
    }
}
