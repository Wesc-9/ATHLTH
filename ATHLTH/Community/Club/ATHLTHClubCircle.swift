import SwiftUI
import Supabase

/// The clubs a club likes to meet. Only those who run the club see the list.
struct ATHLTHClubCircle: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case friend, rival

        var id: String { rawValue }

        var title: String {
            self == .friend
                ? ATHLTHLocalization.choose(english: "Friendly clubs", norwegian: "Vennskapsklubber")
                : ATHLTHLocalization.choose(english: "Rivals", norwegian: "Rivaler")
        }
        var detail: String {
            self == .friend
                ? ATHLTHLocalization.choose(english: "Clubs you like to train and compete with",
                                            norwegian: "Klubber dere liker å trene og konkurrere med")
                : ATHLTHLocalization.choose(english: "The ones you most want to beat",
                                            norwegian: "De dere helst vil slå")
        }
        var symbol: String { self == .friend ? "hands.clap" : "flame" }
    }

    struct Entry: Decodable, Equatable {
        let other_club_id: UUID
        let kind: String
    }

    var clubs: [Kind: [CommunityGroupRecord]] = [:]

    var ids: Set<UUID> { Set(clubs.values.flatMap { $0 }.map(\.id)) }

    func matching(_ kind: Kind, search: String, excluding excluded: Set<UUID>) -> [CommunityGroupRecord] {
        (clubs[kind] ?? []).filter {
            !excluded.contains($0.id) &&
                ATHLTHCommunityDiscoveryPolicy.matches(search, in: [$0.name, $0.locationName])
        }
    }

    /// Keeps the order from the server. A club that is gone is left out.
    static func make(entries: [Entry], cards: [CommunityGroupRecord]) -> ATHLTHClubCircle {
        let byID = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = ATHLTHClubCircle()
        for entry in entries {
            guard let kind = Kind(rawValue: entry.kind), let club = byID[entry.other_club_id] else { continue }
            result.clubs[kind, default: []].append(club)
        }
        return result
    }
}

extension CommunityGroupStore {
    func clubCircle(of club: UUID) async throws -> ATHLTHClubCircle {
        struct Params: Encodable { let p_club: UUID }
        let entries: [ATHLTHClubCircle.Entry] = try await SupabaseEnvironment.client
            .rpc("club_circle", params: Params(p_club: club)).execute().value
        guard !entries.isEmpty else { return ATHLTHClubCircle() }
        let cards = try await clubCards(ids: entries.map(\.other_club_id))
        return ATHLTHClubCircle.make(entries: entries, cards: cards)
    }

    /// No kind takes the club off the list.
    func setClubCircle(_ kind: ATHLTHClubCircle.Kind?, other: UUID, in club: UUID) async throws {
        struct Params: Encodable { let p_club: UUID; let p_other: UUID; let p_kind: String? }
        try await SupabaseEnvironment.client
            .rpc("set_club_circle", params: Params(p_club: club, p_other: other, p_kind: kind?.rawValue)).execute()
    }
}

/// «Vennskapsklubber og rivaler» under Styring.
struct ATHLTHClubCircleView: View {
    let clubID: UUID

    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var circle = ATHLTHClubCircle()
    @State private var loaded = false
    @State private var working = false
    @State private var adding: ATHLTHClubCircle.Kind?
    @State private var error: String?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("These clubs come first when you choose an opponent. Only those who run the club see the list, and the other clubs are not told.",
                        "Disse klubbene kommer først når dere skal velge motstander. Bare dere som styrer klubben ser listen, og de andre klubbene får ikke beskjed."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                ForEach(ATHLTHClubCircle.Kind.allCases) { kind in card(kind) }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Friends and rivals", "Venner og rivaler"))
        .navigationBarTitleDisplayMode(.inline)
        .disabled(working)
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $adding) { kind in
            ATHLTHClubOpponentPicker(excluded: circle.ids.union([clubID]), circleOf: nil, title: kind.title) { club in
                Task { await set(kind, club: club) }
            }
        }
        .athlthClosesWhenClubExits(clubID)
    }

    private func card(_ kind: ATHLTHClubCircle.Kind) -> some View {
        let clubs = circle.clubs[kind] ?? []
        return ATHLTHClubSectionCard(title: kind.title) {
            Text(kind.detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            if !loaded && error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            }
            VStack(spacing: 0) {
                ForEach(clubs) { club in
                    if club.id != clubs.first?.id { Divider() }
                    row(club, kind: kind)
                }
            }
            Button { adding = kind } label: {
                Label(tr("Add a club", "Legg til klubb"), systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(ATHLTHPlanDesign.ink.opacity(0.05), in: .rect(cornerRadius: 14))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!loaded)
            .accessibilityIdentifier("athlth-club-circle-add-\(kind.rawValue)")
        }
    }

    private func row(_ club: CommunityGroupRecord, kind: ATHLTHClubCircle.Kind) -> some View {
        let other: ATHLTHClubCircle.Kind = kind == .friend ? .rival : .friend
        return HStack(spacing: 12) {
            ATHLTHClubCrest(imageURL: club.imageURL, themeKey: club.themeKey, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(club.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                if !club.placeLine.isEmpty {
                    Text(club.placeLine).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Spacer(minLength: 6)
            Menu {
                Button(other == .rival ? tr("Move to rivals", "Flytt til rivaler")
                       : tr("Move to friendly clubs", "Flytt til vennskapsklubber"), systemImage: other.symbol) {
                    Task { await set(other, club: club) }
                }
                Button(tr("Remove", "Fjern"), systemImage: "minus.circle", role: .destructive) {
                    Task { await set(nil, club: club) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(tr("Options for \(club.name)", "Valg for \(club.name)"))
        }
        .frame(minHeight: 60)
    }

    private func load() async {
        do {
            let fresh = try await groups.clubCircle(of: clubID)
            guard !Task.isCancelled else { return }
            circle = fresh
            loaded = true
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = tr("The list could not be loaded. Pull down to try again.",
                            "Listen kunne ikke hentes. Dra ned for å prøve igjen.")
        }
    }

    private func set(_ kind: ATHLTHClubCircle.Kind?, club: CommunityGroupRecord) async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            try await groups.setClubCircle(kind, other: club.id, in: clubID)
            await load()
        } catch {
            self.error = tr("The change was not saved. Try again.", "Endringen ble ikke lagret. Prøv igjen.")
        }
    }
}
