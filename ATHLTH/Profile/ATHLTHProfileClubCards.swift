import SwiftUI

extension ATHLTHProfileClubRow {
    /// Clubs the athlete runs come first, then by name.
    static func ordered(_ rows: [Self]) -> [Self] {
        func rank(_ role: String) -> Int { ["owner", "admin", "captain", "coach"].firstIndex(of: role) ?? 4 }
        return rows.sorted {
            rank($0.role) == rank($1.role)
                ? $0.group.name.localizedCaseInsensitiveCompare($1.group.name) == .orderedAscending
                : rank($0.role) < rank($1.role)
        }
    }

    /// Up to two letters for a club without a logo.
    var initials: String {
        let words = group.name.split(whereSeparator: { $0.isWhitespace || $0 == "-" })
        let letters = words.count > 1 ? words.prefix(2).compactMap(\.first) : words.first.map { [$0.first].compactMap { $0 } } ?? []
        return String(letters).uppercased()
    }

    static func title(isOwn: Bool) -> String {
        isOwn ? ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber")
              : ATHLTHLocalization.choose(english: "Clubs", norwegian: "Klubber")
    }
}

struct ATHLTHProfileClubArtwork: View {
    let row: ATHLTHProfileClubRow
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        Group {
            if let url = row.group.imageURL.flatMap(URL.init(string:)) {
                ATHLTHStorageImage(url: url, maxPixelSize: 240) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8) }
        .accessibilityHidden(true)
    }

    /// The club's own color and letters, not the same shield for every club.
    private var placeholder: some View {
        LinearGradient(colors: [row.group.clubTheme.forest.opacity(0.82), row.group.clubTheme.forest],
                       startPoint: .top, endPoint: .bottom)
            .overlay {
                Text(row.initials)
                    .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
    }
}

/// All clubs in a full-width card.
struct ATHLTHProfileClubsCard: View {
    let rows: [ATHLTHProfileClubRow]
    var isOwn = true

    var body: some View {
        if !rows.isEmpty {
            let clubs = ATHLTHProfileClubRow.ordered(rows)
            VStack(alignment: .leading, spacing: 8) {
                ATHLTHProfileCardHeader(title: ATHLTHProfileClubRow.title(isOwn: isOwn), icon: "shield.fill") {
                    if clubs.count > 1 { Text("\(clubs.count)") }
                }
                VStack(spacing: 0) {
                    ForEach(clubs) { row in
                        NavigationLink { CommunityGroupDetailView(group: row.group) } label: { line(row) }
                            .buttonStyle(.plain)
                        if row.id != clubs.last?.id {
                            Rectangle().fill(ATHLTHPlanDesign.accentInk.opacity(0.09))
                                .frame(height: 1).padding(.leading, 58)
                        }
                    }
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthTrainPaper()
            .foregroundStyle(ATHLTHPlanDesign.ink)
        }
    }

    /// Own list only: private clubs are never shown to others.
    private func subtitle(_ row: ATHLTHProfileClubRow) -> String {
        var parts = [row.roleLabel]
        if !row.group.locationName.isEmpty { parts.append(row.group.locationName) }
        if isOwn && row.group.visibility != "public" {
            parts.append(ATHLTHLocalization.choose(english: "Private", norwegian: "Privat"))
        }
        return parts.joined(separator: " · ")
    }

    private func line(_ row: ATHLTHProfileClubRow) -> some View {
        HStack(spacing: 12) {
            ATHLTHProfileClubArtwork(row: row, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.group.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(subtitle(row))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk).accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The clubs column. A club row opens that club; the heading opens the list
/// of all of them.
struct ATHLTHProfileCompactClubsCard: View {
    let rows: [ATHLTHProfileClubRow]
    var isOwn = true

    static let listed = 3

    var body: some View {
        let clubs = ATHLTHProfileClubRow.ordered(rows)
        VStack(alignment: .leading, spacing: 4) {
            NavigationLink { destination(clubs) } label: {
                HStack(spacing: 3) {
                    ATHLTHProfileColumnHeader(title: ATHLTHProfileClubRow.title(isOwn: isOwn))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-profile-all-clubs")

            // As in the most trained card: the list stands clear of the
            // heading, midway towards the lower edge.
            Spacer(minLength: 10)
            if clubs.isEmpty {
                Text(ATHLTHLocalization.choose(english: "No clubs yet", norwegian: "Ingen klubber ennå"))
                    .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                ForEach(clubs.prefix(Self.listed)) { row in
                    NavigationLink { CommunityGroupDetailView(group: row.group) } label: { line(row) }
                        .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
            if clubs.count > Self.listed {
                NavigationLink { destination(clubs) } label: {
                    Text(ATHLTHLocalization.choose(english: "+\(clubs.count - Self.listed) more",
                                                   norwegian: "+\(clubs.count - Self.listed) til"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .athlthProfileColumnCard()
        .foregroundStyle(ATHLTHPlanDesign.ink)
    }

    private func line(_ row: ATHLTHProfileClubRow) -> some View {
        HStack(spacing: 7) {
            ATHLTHProfileClubArtwork(row: row, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.group.name).font(.caption2.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                Text(row.roleLabel).font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func destination(_ clubs: [ATHLTHProfileClubRow]) -> some View {
        ScrollView {
            if clubs.isEmpty {
                ContentUnavailableView(ATHLTHLocalization.choose(english: "No clubs", norwegian: "Ingen klubber"), systemImage: "shield")
            } else {
                ATHLTHProfileClubsCard(rows: clubs, isOwn: isOwn).padding(16)
            }
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHProfileClubRow.title(isOwn: isOwn))
        .navigationBarTitleDisplayMode(.inline)
    }
}
