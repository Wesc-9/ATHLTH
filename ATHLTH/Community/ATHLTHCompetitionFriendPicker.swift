import SwiftUI

/// Friends shown directly on the competition form. Tapping a row selects the
/// friend, tapping again removes them.
struct ATHLTHCompetitionFriendPicker: View {
    let friends: [SocialProfileCard]
    let recentRivals: [UUID]
    let chosenIDs: Set<UUID>
    /// One opponent in a duel: choosing another friend replaces the first.
    let single: Bool
    let limit: Int
    var emptyText: String? = nil
    let onToggle: (SocialProfileCard) -> Void

    @State private var search = ""
    @State private var showsAll = false
    private static let collapsedCount = 5

    private var ordered: [SocialProfileCard] {
        Self.ordered(friends, recentRivals: recentRivals)
    }

    /// Recent rivals first, then by name. The order never depends on what is
    /// selected, so rows do not move under the finger.
    static func ordered(_ friends: [SocialProfileCard], recentRivals: [UUID]) -> [SocialProfileCard] {
        var rank: [UUID: Int] = [:]
        for (index, id) in recentRivals.enumerated() where rank[id] == nil { rank[id] = index }
        return friends.sorted {
            let left = rank[$0.userID] ?? Int.max, right = rank[$1.userID] ?? Int.max
            if left != right { return left < right }
            return $0.resolvedName.localizedStandardCompare($1.resolvedName) == .orderedAscending
        }
    }

    /// Selected friends stay visible even when the list is shortened.
    static func visible(_ ordered: [SocialProfileCard], chosen: Set<UUID>, query: String,
                        showsAll: Bool, collapsedCount: Int) -> [SocialProfileCard] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            return ordered.filter {
                $0.resolvedName.localizedStandardContains(clean) || ($0.username ?? "").localizedStandardContains(clean)
            }
        }
        guard !showsAll else { return ordered }
        return ordered.enumerated().filter { $0.offset < collapsedCount || chosen.contains($0.element.userID) }.map(\.element)
    }

    var body: some View {
        let all = ordered
        let shown = Self.visible(all, chosen: chosenIDs, query: search, showsAll: showsAll, collapsedCount: Self.collapsedCount)
        VStack(alignment: .leading, spacing: 10) {
            if all.isEmpty {
                Text(emptyText ?? ATHLTHLocalization.choose(
                    english: "No friends to choose yet. You must follow each other to compete.",
                    norwegian: "Ingen venner å velge ennå. Dere må følge hverandre for å konkurrere."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            } else {
                if all.count > Self.collapsedCount + 1 { searchField }
                VStack(spacing: 0) {
                    ForEach(shown, id: \.userID) { friend in
                        if friend.userID != shown.first?.userID {
                            Rectangle().fill(ATHLTHPlanDesign.outline.opacity(0.7))
                                .frame(height: 0.7).padding(.leading, 62)
                        }
                        row(friend)
                    }
                    if shown.isEmpty {
                        Text(ATHLTHLocalization.choose(english: "No friends match the search.", norwegian: "Ingen venner passer til søket."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                }
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8).allowsHitTesting(false)
                }
                if search.isEmpty && all.count > Self.collapsedCount {
                    Button { showsAll.toggle() } label: {
                        Text(showsAll
                             ? ATHLTHLocalization.choose(english: "Show fewer", norwegian: "Vis færre")
                             : ATHLTHLocalization.choose(english: "Show all \(all.count) friends", norwegian: "Vis alle \(all.count) venner"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(ATHLTHTrainDesign.secondary)
            TextField(ATHLTHLocalization.choose(english: "Search friends", norwegian: "Søk blant venner"), text: $search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(ATHLTHTrainDesign.secondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Clear search", norwegian: "Tøm søket"))
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
    }

    private func row(_ friend: SocialProfileCard) -> some View {
        let chosen = chosenIDs.contains(friend.userID)
        let blocked = !chosen && !single && chosenIDs.count >= limit
        return Button { onToggle(friend) } label: {
            HStack(spacing: 12) {
                SocialAvatar(profile: friend, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(friend.resolvedName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    if !friend.usernameLabel.isEmpty && friend.usernameLabel != friend.resolvedName {
                        Text(friend.usernameLabel)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: chosen ? "checkmark" : "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(chosen ? Color.white : ATHLTHPlanDesign.accentInk)
                    .frame(width: 30, height: 30)
                    .background(chosen ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.selectedSurface, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(chosen ? ATHLTHPlanDesign.selectedSurface.opacity(0.6) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(blocked)
        .opacity(blocked ? 0.45 : 1)
        .accessibilityLabel(friend.resolvedName)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }
}
