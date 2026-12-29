import SwiftUI

/// The friend line used wherever participants are chosen. Tapping a friend
/// selects them, tapping again removes them; "Others" opens the full list.
struct ATHLTHCompetitionFriendPicker: View {
    let friends: [SocialProfileCard]
    let recentRivals: [UUID]
    let chosenIDs: Set<UUID>
    /// One opponent in a duel: choosing another friend replaces the first.
    let single: Bool
    let limit: Int
    var emptyText: String? = nil
    /// Shows a "None" choice first, for a workout that may be done alone.
    var onNone: (() -> Void)? = nil
    /// Replaces the built-in list behind "Others".
    var onOthers: (() -> Void)? = nil
    let onToggle: (SocialProfileCard) -> Void

    @State private var search = ""
    @State private var showingAll = false
    private static let lineCount = 8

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

    /// How many are chosen, and how many more there is room for.
    static func selectionText(chosen: Int, limit: Int,
                              norwegian: Bool = ATHLTHLocalization.isNorwegian) -> String {
        let first = norwegian ? "\(chosen) valgt" : "\(chosen) selected"
        // Some lists have no limit.
        guard limit <= 1_000 else { return first }
        let left = max(0, limit - chosen)
        if left == 0 { return first + (norwegian ? " · det er fullt" : " · it is full") }
        if norwegian { return first + " · plass til \(left)" + (chosen > 0 ? " til" : "") }
        return first + " · room for \(left)" + (chosen > 0 ? " more" : "")
    }

    var body: some View {
        let all = ordered
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 9) {
                        if let onNone {
                            Button(action: onNone) {
                                symbolTile(ATHLTHLocalization.choose(english: "None", norwegian: "Ingen"),
                                           symbol: "person.fill", selected: chosenIDs.isEmpty)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(chosenIDs.isEmpty ? [.isSelected] : [])
                        }
                        ForEach(Self.visible(all, chosen: chosenIDs, query: "", showsAll: false,
                                             collapsedCount: Self.lineCount), id: \.userID) { friend in
                            friendTile(friend)
                        }
                    }
                    .padding(.vertical, 3)
                }
                Button {
                    if let onOthers { onOthers() } else { showingAll = true }
                } label: {
                    symbolTile(ATHLTHLocalization.choose(english: "Others", norwegian: "Andre"),
                               symbol: "person.2.fill", selected: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "View and search all friends",
                                                              norwegian: "Vis og søk blant alle venner"))
            }
            if all.isEmpty {
                Text(emptyText ?? ATHLTHLocalization.choose(
                    english: "No friends to choose yet. You must follow each other to compete.",
                    norwegian: "Ingen venner å velge ennå. Dere må følge hverandre for å konkurrere."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .sheet(isPresented: $showingAll) { allFriends }
    }

    private func isBlocked(_ friend: SocialProfileCard) -> Bool {
        !chosenIDs.contains(friend.userID) && !single && chosenIDs.count >= limit
    }

    private func friendTile(_ friend: SocialProfileCard) -> some View {
        let chosen = chosenIDs.contains(friend.userID)
        let blocked = isBlocked(friend)
        return Button { onToggle(friend) } label: {
            tile(friend.resolvedName.split(separator: " ").first.map(String.init) ?? friend.resolvedName,
                 selected: chosen) {
                SocialAvatar(profile: friend, size: 46)
            }
        }
        .buttonStyle(.plain)
        .disabled(blocked)
        .opacity(blocked ? 0.45 : 1)
        .accessibilityLabel(friend.resolvedName)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }

    private func symbolTile(_ title: String, symbol: String, selected: Bool) -> some View {
        tile(title, selected: selected) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.accent)
                .frame(width: 46, height: 46)
                .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
        }
    }

    private func tile<Picture: View>(_ title: String, selected: Bool,
                                     @ViewBuilder picture: () -> Picture) -> some View {
        VStack(spacing: 6) {
            picture()
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: 72)
        .padding(.vertical, 7)
        .background(selected ? ATHLTHPlanDesign.selectedSurface : Color.clear,
                    in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .stroke(selected ? ATHLTHPlanDesign.accent : Color.clear, lineWidth: 1.5)
        }
        .contentShape(Rectangle())
    }

    private var allFriends: some View {
        let shown = Self.visible(ordered, chosen: chosenIDs, query: search, showsAll: true,
                                 collapsedCount: Self.lineCount)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    searchField
                    if !single {
                        Text(Self.selectionText(chosen: chosenIDs.count, limit: limit))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(.easeOut(duration: 0.18), value: chosenIDs.count)
                            .padding(.leading, 4)
                            .accessibilityIdentifier("athlth-friend-picker-count")
                    }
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
                    .background(ATHLTHPlanDesign.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(16)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { showingAll = false }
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
        let blocked = isBlocked(friend)
        return Button {
            onToggle(friend)
            if single { showingAll = false }
        } label: {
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
