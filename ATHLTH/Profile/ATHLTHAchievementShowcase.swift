import SwiftUI

/// Ordered, account-private showcase tokens. The existing record-selection
/// table accepts up to four strings and its RLS and realtime invalidation
/// are already account scoped. Legacy raw record keys remain readable.
enum ATHLTHShowcaseItem: Hashable, Identifiable {
    case record(ProfileFeaturedRecordKind)
    case award(String)

    static let limit = 4
    private static let emptyToken = "showcase:empty"

    var id: String {
        switch self {
        case .record(let kind): "record:" + kind.rawValue
        case .award(let id): "award:" + id
        }
    }

    static func isUnified(_ raw: String) -> Bool {
        raw.split(separator: ",").contains {
            $0 == emptyToken || $0.hasPrefix("record:") || $0.hasPrefix("award:")
        }
    }

    static func decode(_ raw: String, legacyAwards: [String] = []) -> [Self] {
        let unified = isUnified(raw)
        var items = raw.split(separator: ",").compactMap { token -> Self? in
            if token.hasPrefix("record:"),
               let kind = ProfileFeaturedRecordKind(rawValue: String(token.dropFirst(7))) {
                return .record(kind)
            }
            if token.hasPrefix("award:"), token.count > 6 {
                return .award(String(token.dropFirst(6)))
            }
            if !unified, let kind = ProfileFeaturedRecordKind(rawValue: String(token)) {
                return .record(kind)
            }
            return nil
        }
        if !unified { items += legacyAwards.map(Self.award) }
        var seen = Set<Self>()
        return Array(items.filter { seen.insert($0).inserted }.prefix(limit))
    }

    static func encode(_ items: [Self]) -> String {
        var seen = Set<Self>()
        let ids = items.filter { seen.insert($0).inserted }.prefix(limit).map(\.id)
        return ids.isEmpty ? emptyToken : ids.joined(separator: ",")
    }

    static func serverKeys(_ raw: String) -> [String] {
        if isUnified(raw) { return encode(decode(raw)).split(separator: ",").map(String.init) }
        return ProfileFeaturedRecordKind.decodedSelection(from: raw).map(\.rawValue)
    }

    static func fromServer(_ keys: [String]) -> String {
        let raw = keys.joined(separator: ",")
        if isUnified(raw) { return encode(decode(raw)) }
        return ProfileFeaturedRecordKind.encodedSelection(keys.compactMap(ProfileFeaturedRecordKind.init(rawValue:)))
    }

    static func toggled(_ item: Self, in items: [Self]) -> [Self] {
        if items.contains(item) { return items.filter { $0 != item } }
        guard items.count < limit else { return items }
        return items + [item]
    }

    /// The new item takes the exact place of the old one. If it is already
    /// shown, the two trade places instead of appearing twice.
    static func replacing(_ old: Self, with new: Self, in items: [Self]) -> [Self] {
        guard old != new, let index = items.firstIndex(of: old) else { return items }
        var updated = items
        if let existing = items.firstIndex(of: new) {
            updated.swapAt(index, existing)
        } else {
            updated[index] = new
        }
        return updated
    }

    /// Keep awards and their relative order when an older record-only
    /// editor is used. Fill only free positions; never evict an award.
    static func replacingRecords(_ records: [ProfileFeaturedRecordKind], in items: [Self]) -> [Self] {
        let awards = items.filter { if case .award = $0 { return true }; return false }
        var iterator = records.prefix(max(0, limit - awards.count)).makeIterator()
        var result = items.compactMap { item -> Self? in
            if case .award = item { return item }
            return iterator.next().map(Self.record)
        }
        while let record = iterator.next() { result.append(.record(record)) }
        return decode(encode(result))
    }
}

struct ATHLTHShowcaseShelf: View {
    let items: [ATHLTHShowcaseItem]
    let recordValues: [ProfileFeaturedRecordKind: String]
    let awards: [TrophyProgressItem]
    var editable = true
    var onDark = false
    let onSelect: (ATHLTHShowcaseItem?) -> Void

    private var ink: Color { onDark ? .white : ATHLTHPlanDesign.ink }
    private var dim: Color { onDark ? Color.white.opacity(0.66) : ATHLTHPlanDesign.secondaryInk }

    /// The same sizes as the figures in the competition statistics.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(dim)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<ATHLTHShowcaseItem.limit, id: \.self) { index in
                if items.indices.contains(index) {
                    let item = items[index]
                    if editable {
                        Button { onSelect(item) } label: { tile(item) }
                            .buttonStyle(.plain)
                    } else {
                        tile(item)
                    }
                } else if editable {
                    Button { onSelect(nil) } label: {
                        Image(systemName: "plus")
                            .font(.title3.weight(.light))
                            .foregroundStyle(dim)
                            .frame(width: 44, height: 44)
                            .background(onDark ? Color.white.opacity(0.08) : ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 14))
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .top)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Choose achievement", norwegian: "Velg utmerkelse"))
                }
            }
        }
    }

    @ViewBuilder private func tile(_ item: ATHLTHShowcaseItem) -> some View {
        switch item {
        case .record(let kind):
            VStack(spacing: 4) {
                ATHLTHRecordMark(kind: kind)
                    .padding(.bottom, 2)
                Text(recordValues[kind] ?? "—")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                caption(kind.showcaseTitle)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        case .award(let id):
            if let award = awards.first(where: { $0.id == id && $0.isUnlocked && !$0.isPrivateGoalAward }) {
                VStack(spacing: 4) {
                    ATHLTHTrophyCoreView(trophy: award, size: 44)
                        .frame(height: 49)
                    caption(award.title)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            } else {
                Image(systemName: "rosette")
                    .foregroundStyle(dim)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Achievement not loaded", norwegian: "Utmerkelse ikke lastet"))
            }
        }
    }
}
