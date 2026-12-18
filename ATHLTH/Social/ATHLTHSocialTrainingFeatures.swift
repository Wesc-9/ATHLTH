import SwiftUI
import Supabase

extension SupabaseSocialService {
    struct LiveTrainingStatus: Decodable {
        let startedAt: Date
        let status: String
        let endedAt: Date?
        enum CodingKeys: String, CodingKey {
            case startedAt = "started_at", status, endedAt = "ended_at"
        }
    }

    func friendLiveTraining(friend: UUID, owner: UUID) async throws -> LiveTrainingStatus? {
        guard currentUserID == owner, friend != owner else { return nil }
        struct Params: Encodable { let target_user_id: UUID }
        let rows: [LiveTrainingStatus] = try await client.rpc("read_shared_friend_live_training",
            params: Params(target_user_id: friend)).execute().value
        guard currentUserID == owner, !Task.isCancelled, let row = rows.first,
              row.endedAt == nil, (0...43200).contains(Date().timeIntervalSince(row.startedAt)) else { return nil }
        return row
    }

    func findTrainingPartners(focus: ProfileTrainingFocus, similar5K: Bool, owner: UUID) async throws -> [SocialProfileCard] {
        struct Params: Encodable {
            let p_focus: String
            let p_similar_5k: Bool
        }
        struct Match: Decodable {
            let user_id: UUID
        }
        guard currentUserID == owner else { throw CancellationError() }
        let rows: [Match] = try await client.rpc("find_shared_training_partners",
            params: Params(p_focus: focus.rawValue, p_similar_5k: similar5K && focus == .running)).execute().value
        let cards = try await loadProfileCards(for: Set(rows.map(\.user_id)))
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        return cards.filter { $0.userID != owner && $0.isPublicProfile }
            .sorted { $0.resolvedName.localizedCaseInsensitiveCompare($1.resolvedName) == .orderedAscending }
    }
}

struct ATHLTHFriendLiveTrainingView: View {
    let friend: UUID
    let owner: UUID
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: SupabaseSocialService.LiveTrainingStatus?
    @State private var loading = true

    private var allowed: Bool {
        scenePhase == .active && social.currentUserID == owner && social.isMutualFollow(friend) &&
        !social.isMarketplaceCreatorBlocked(friend)
    }
    var body: some View {
        List {
            if allowed, let status {
                Label(status.status == "paused" ? tr("Paused", "På pause") : tr("Training now", "Trener nå"), systemImage: "figure.run")
                    .font(.headline)
                LabeledContent(tr("Started", "Startet"), value: status.startedAt.formatted(date: .omitted, time: .shortened))
            } else if allowed && loading {
                ProgressView()
            } else {
                ContentUnavailableView(tr("No shared live training", "Ingen delt liveøkt"), systemImage: "lock")
            }
        }
        .navigationTitle(tr("Live training", "Live trening"))
        .task(id: allowed) {
            status = nil
            loading = allowed
            guard allowed else { return }
            let service = SupabaseSocialService()
            while !Task.isCancelled && allowed {
                let result = try? await service.friendLiveTraining(friend: friend, owner: owner)
                guard !Task.isCancelled, allowed else { return }
                status = result
                loading = false
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                status = nil
            }
        }
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
}

struct ATHLTHTrainingPartnerFinderView: View {
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var focus = ProfileTrainingFocus.running
    @State private var similar = false
    @State private var query: Query?
    @State private var results: [SocialProfileCard] = []
    @State private var loading = false
    @State private var failed = false
    private struct Query: Hashable {
        let id = UUID()
        let owner: UUID
        let focus: ProfileTrainingFocus
        let similar: Bool
    }
    var body: some View {
        List {
            Section {
                Picker(tr("Training interest", "Treningsinteresse"), selection: $focus) {
                    ForEach(ProfileTrainingFocus.allCases) { value in Text(value.title).tag(value) }
                }
                if focus == .running {
                    Toggle(tr("Similar shared 5 km record (±15%)", "Lignende delt 5 km-rekord (±15 %)"), isOn: $similar)
                }
                Button(tr("Find training partners", "Finn treningspartnere")) {
                    guard let owner = social.currentUserID else { return }
                    results = []; failed = false; loading = true
                    query = .init(owner: owner, focus: focus, similar: similar && focus == .running)
                }.disabled(social.currentUserID == nil || loading)
            } footer: {
                Text(tr("Only discoverable public profiles with shared training interests. Similar records require both users to share their running records publicly.", "Kun søkbare offentlige profiler med delte treningsinteresser. Lignende rekord krever at begge deler løpsrekorder offentlig."))
            }
            if loading { ProgressView() }
            else if failed { Text(tr("Partner search is unavailable. Try again later.", "Partnersøk er ikke tilgjengelig. Prøv igjen senere.")) }
            else if query != nil && results.isEmpty { Text(tr("No matching shared profiles", "Ingen delte profiler som passer")) }
            if let query, social.currentUserID == query.owner, scenePhase == .active {
                ForEach(results.filter { !social.isMarketplaceCreatorBlocked($0.userID) }) { card in
                    NavigationLink { FriendProfileView(userID: card.userID) } label: {
                        VStack(alignment: .leading) {
                            Text(card.resolvedName)
                            if !card.usernameLabel.isEmpty { Text(card.usernameLabel).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle(tr("Training partners", "Treningspartnere"))
        .onChange(of: focus) { _, _ in reset() }
        .onChange(of: similar) { _, _ in reset() }
        .onChange(of: social.currentUserID) { _, _ in reset() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { reset() } }
        .task(id: query) {
            guard let request = query, social.currentUserID == request.owner else { return }
            do {
                let cards = try await SupabaseSocialService().findTrainingPartners(focus: request.focus, similar5K: request.similar, owner: request.owner)
                guard query == request, !Task.isCancelled, social.currentUserID == request.owner else { return }
                results = cards
                loading = false
            } catch {
                guard query == request, !Task.isCancelled else { return }
                failed = true; loading = false
            }
        }
    }
    private func reset() { query = nil; results = []; failed = false; loading = false }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
}

struct ATHLTHPersonalRecordSharePayload: Identifiable {
    let id = UUID()
    let owner: UUID
    let title: String
    let value: String
}

struct ATHLTHPersonalRecordShareView: View {
    let payload: ATHLTHPersonalRecordSharePayload
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var failed = false

    private var allowed: Bool { session.signedIn && session.profile.userID == payload.owner }
    private var card: some View {
        VStack(spacing: 16) {
            ATHLTHShareOfficialBrand(ink: Color(red: 0.69, green: 0.50, blue: 0.24))
            Spacer(minLength: 0)
            Image(systemName: "trophy").font(.system(size: 35, weight: .light))
                .foregroundStyle(Color(red: 0.69, green: 0.50, blue: 0.24))
            Text(payload.title).font(.headline).multilineTextAlignment(.center)
            Text(payload.value).font(.system(size: 45, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.35).lineLimit(2).multilineTextAlignment(.center)
            Spacer(minLength: 0)
            Text(ATHLTHLocalization.choose(english: "Personal milestone", norwegian: "Personlig milepæl"))
                .font(.caption)
        }
        .padding(24).frame(width: 320, height: 320)
        .foregroundStyle(Color(red: 0.15, green: 0.16, blue: 0.17))
        .background(Color(red: 0.98, green: 0.96, blue: 0.91))
    }
    var body: some View {
        VStack(spacing: 20) {
            if allowed {
                card.clipShape(RoundedRectangle(cornerRadius: 20))
                    .accessibilityElement(children: .combine)
                if let file {
                    ShareLink(item: file) {
                        Label(ATHLTHLocalization.choose(english: "Share image", norwegian: "Del bilde"), systemImage: "square.and.arrow.up")
                    }.buttonStyle(.borderedProminent)
                } else if failed {
                    Text(ATHLTHLocalization.choose(english: "Could not create image", norwegian: "Kunne ikke lage bildet"))
                } else { ProgressView() }
            }
        }
        .padding()
        .navigationTitle(ATHLTHLocalization.choose(english: "Share record", norwegian: "Del rekord"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() } } }
        .task(id: allowed) {
            guard allowed else { removeFile(); dismiss(); return }
            guard file == nil else { return }
            let renderer = ImageRenderer(content: card.environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
            renderer.scale = 3
            guard let data = renderer.uiImage?.pngData() else { failed = true; return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("ATHLTH-record-\(UUID()).png")
            do { try data.write(to: url, options: .atomic); file = url } catch { failed = true }
        }
        .onDisappear { removeFile() }
    }
    private func removeFile() {
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }
}
