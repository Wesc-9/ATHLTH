import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

enum ATHLTHProfileSection: String, Codable, CaseIterable, Identifiable {
    case activity, records, clubs, competitions, trophies, trainingProfile, gear, pets, workouts, moments, mostTrained
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mostTrained: return ATHLTHLocalization.choose(english: "Most trained", norwegian: "Mest trent")
        case .activity: return ATHLTHLocalization.choose(english: "Training activity", norwegian: "Treningsaktivitet")
        case .records: return ATHLTHLocalization.choose(english: "Featured records", norwegian: "Utvalgte rekorder")
        case .clubs: return ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber")
        case .competitions: return ATHLTHLocalization.choose(english: "Competition statistics", norwegian: "Konkurransestatistikk")
        case .trophies: return ATHLTHLocalization.choose(english: "Achievements", norwegian: "Utmerkelser")
        case .trainingProfile: return ATHLTHLocalization.choose(english: "Training profile", norwegian: "Treningsprofil")
        case .gear: return ATHLTHLocalization.choose(english: "My gear", norwegian: "Mitt utstyr")
        case .pets: return ATHLTHLocalization.choose(english: "Pets", norwegian: "Kjæledyr")
        case .workouts: return ATHLTHLocalization.choose(english: "Published workouts", norwegian: "Publiserte økter")
        case .moments: return ATHLTHLocalization.choose(english: "Published photos", norwegian: "Publiserte bilder")
        }
    }
}

struct ATHLTHProfileLayout: Codable, Equatable {
    static let defaultOrder: [ATHLTHProfileSection] = [.trophies, .records, .gear, .competitions, .trainingProfile, .mostTrained, .clubs, .workouts, .moments]
    var order: [ATHLTHProfileSection] = ATHLTHProfileLayout.defaultOrder
    var hidden: Set<ATHLTHProfileSection> = []
    var sections: [ATHLTHProfileSection] {
        var seen = Set<ATHLTHProfileSection>()
        let previousDefault: [ATHLTHProfileSection] = [.trophies, .records, .activity, .competitions, .gear, .trainingProfile, .clubs, .pets, .workouts, .moments]
        let preferred = order == ATHLTHProfileSection.allCases || order == previousDefault || order == ATHLTHProfileSection.allCases.filter({ $0 != .mostTrained }) ? Self.defaultOrder : order
        return (preferred + Self.defaultOrder).filter { Self.defaultOrder.contains($0) && seen.insert($0).inserted }
    }
    var visible: [ATHLTHProfileSection] { sections.filter { !hidden.contains($0) } }
    /// Both cards in each pair share a presentation slot, while their
    /// visibility preferences remain independently configurable.
    var presentationSections: [ATHLTHProfileSection] {
        var emittedAchievements = false
        var emittedTraining = false
        return visible.filter { section in
            switch section {
            case .records, .trophies:
                guard !emittedAchievements else { return false }
                emittedAchievements = true
            case .trainingProfile, .mostTrained, .clubs:
                guard !emittedTraining else { return false }
                emittedTraining = true
            default: break
            }
            return true
        }
    }
    static func load(owner: UUID) -> Self {
        AccountLocalStorage.read(Self.self, name: "profileLayout", userID: owner) ?? Self()
    }
}

enum ATHLTHProfileAudience: String, CaseIterable, Identifiable {
    case owner, friend, publicViewer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .owner: return ATHLTHLocalization.choose(english: "Me", norwegian: "Meg")
        case .friend: return ATHLTHLocalization.choose(english: "Friend", norwegian: "Venn")
        case .publicViewer: return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        }
    }
    func allows(_ scope: String) -> Bool {
        self == .owner || scope == "public" || (self == .friend && scope == "friends")
    }
    func permits(_ section: String, enabled: Bool, settings: SocialPrivacySettings?) -> Bool {
        if self == .owner { return true }
        guard let settings else { return false }
        return enabled && allows(settings.profileVisibility) && allows(section)
    }
}

struct ATHLTHProfileHeroStat: View {
    let value: String
    let title: String
    let icon: String
    var body: some View {
        VStack(spacing: 3) {
            Label(value, systemImage: icon)
                .font(.subheadline.bold().monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(.black.opacity(0.43), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.12)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

struct ATHLTHProfileActivityDay: Identifiable, Equatable {
    let date: Date
    let count: Int
    var id: Date { date }
    static func week(dates: [Date], now: Date = .now, calendar: Calendar = .current) -> [Self] {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        var counts: [Date: Int] = [:]
        for date in dates where date >= start && date <= now {
            counts[calendar.startOfDay(for: date), default: 0] += 1
        }
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { Self(date: $0, count: counts[$0, default: 0]) }
        }
    }
}

struct ATHLTHProfileActivityCard: View {
    let days: [ATHLTHProfileActivityDay]
    var shared = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(shared ? ATHLTHLocalization.choose(english: "Shared activity", norwegian: "Delt aktivitet") : ATHLTHLocalization.choose(english: "Training activity", norwegian: "Treningsaktivitet"), systemImage: "chart.bar.xaxis")
                    .font(.headline)
                Spacer()
                Text(ATHLTHLocalization.choose(english: "7 days", norwegian: "7 dager"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            let maxCount = max(1, days.map(\.count).max() ?? 0)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days) { day in
                    VStack(spacing: 6) {
                        Text(day.count.formatted()).font(.caption.monospacedDigit())
                        RoundedRectangle(cornerRadius: 5)
                            .fill(day.count > 0 ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.accentInk.opacity(0.12))
                            .frame(height: max(5, 64 * CGFloat(day.count) / CGFloat(maxCount)))
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue(day.count.formatted())
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
         .background(ATHLTHPlanDesign.selectedSurface.opacity(0.45), in: RoundedRectangle(cornerRadius: 22))
        .foregroundStyle(ATHLTHPlanDesign.ink)
    }
}

/// Only an identifier is shared; the visitor must authenticate and pass RLS.
struct ATHLTHProfileLink: Identifiable, Equatable {
    let id: UUID

    /// Turn on when athlth.com/p/ and its apple-app-site-association file are
    /// live (see web/README.md). Until then a shared code opens the app directly,
    /// because a web address without the page would lead nowhere.
    static let webPageIsLive = false
    private static let webHosts: Set<String> = ["athlth.com", "www.athlth.com"]

    var url: URL { Self.webPageIsLive ? webURL : appURL }

    var appURL: URL { URL(string: "athlth://profile/\(id.uuidString.lowercased())")! }

    /// Opens ATHLTH when it is installed and the App Store when it is not.
    /// The identifier is packed to 22 characters to keep the QR code open.
    var webURL: URL { URL(string: "https://athlth.com/p/?" + token)! }

    private var token: String {
        withUnsafeBytes(of: id.uuid) { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func parse(_ url: URL) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.fragment == nil, parts.user == nil, parts.password == nil, parts.port == nil,
              let host = parts.host?.lowercased() else { return nil }
        switch parts.scheme?.lowercased() {
        case "athlth":
            guard host == "profile", parts.query == nil, parts.path.first == "/",
                  let id = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
            return .init(id: id)
        case "https":
            guard webHosts.contains(host), parts.path == "/p" || parts.path == "/p/",
                  let token = parts.query, let id = uuid(from: token) else { return nil }
            return .init(id: id)
        default:
            return nil
        }
    }

    private static func uuid(from token: String) -> UUID? {
        guard token.count == 22 else { return nil }
        let base64 = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + "=="
        guard let data = Data(base64Encoded: base64), data.count == 16 else { return nil }
        let b = [UInt8](data)
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

/// The athlete's own profile in the shared menu, with a QR code on the card.
struct ATHLTHProfileShareView: View {
    let link: ATHLTHProfileLink
    var showsDone = false
    @EnvironmentObject private var session: AppSessionStore

    private var name: String {
        let clean = session.profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "@" + session.profile.username : clean
    }

    var body: some View {
        ATHLTHShareView(payload: .profile(owner: session.profile.userID, name: name, link: link), showsDone: showsDone)
    }
}

struct ATHLTHProfileClubRow: Identifiable, Hashable {
    let group: CommunityGroupRecord
    let role: String
    var id: UUID { group.id }
    var roleLabel: String {
        switch role {
        case "owner": return ATHLTHLocalization.choose(english: "Owner", norwegian: "Eier")
        case "admin": return ATHLTHLocalization.choose(english: "Admin", norwegian: "Administrator")
        case "captain": return ATHLTHLocalization.choose(english: "Captain", norwegian: "Kaptein")
        case "coach": return ATHLTHLocalization.choose(english: "Coach", norwegian: "Trener")
        default: return ATHLTHLocalization.choose(english: "Member", norwegian: "Medlem")
        }
    }
}

struct ATHLTHProfileClubsCard: View {
    let rows: [ATHLTHProfileClubRow]
    var commonIDs: Set<UUID> = []
    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label(ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber"), systemImage: "shield").font(.headline)
                ForEach(rows) { row in
                    NavigationLink {
                        CommunityGroupDetailView(group: row.group)
                    } label: {
                        HStack(spacing: 12) {
                            ATHLTHProfileClubArtwork(row: row, size: 38)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.group.name).font(.subheadline.bold())
                                Text(row.roleLabel).font(.caption).foregroundStyle(.secondary)
                                if commonIDs.contains(row.id) {
                                    Text(ATHLTHLocalization.choose(english: "Common club", norwegian: "Felles klubb")).font(.caption2)
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                    }.buttonStyle(.plain)
                }
            }
            .padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .athlthTrainPaper()
            .foregroundStyle(ATHLTHPlanDesign.ink)
        }
    }

}

struct ATHLTHProfileClubArtwork: View {
    let row: ATHLTHProfileClubRow
    let size: CGFloat
    var body: some View {
        Group {
            if let value = row.group.imageURL,
               let url = URL(string: value) {
                ATHLTHStorageImage(url: url, maxPixelSize: 160) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: placeholder
                    }
                }
            } else { placeholder }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }
    private var placeholder: some View {
        Image(systemName: "shield.fill")
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ATHLTHPlanDesign.selectedSurface)
    }
}

struct ATHLTHProfileCompactClubsCard: View {
    let rows: [ATHLTHProfileClubRow]
    var body: some View {
        NavigationLink {
            ScrollView {
                if rows.isEmpty {
                    ContentUnavailableView(ATHLTHLocalization.choose(english: "No clubs", norwegian: "Ingen klubber"), systemImage: "shield")
                } else {
                    ATHLTHProfileClubsCard(rows: rows).padding(14)
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber"))
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ATHLTHProfileColumnHeader(
                    title: ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber"),
                    icon: "shield.fill"
                )
                if let first = rows.first {
                    VStack(spacing: 5) {
                        ATHLTHProfileClubArtwork(row: first, size: 58)
                            .overlay {
                                RoundedRectangle(cornerRadius: 9)
                                    .strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.45), lineWidth: 1)
                            }
                        Text(first.group.name)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(first.roleLabel.uppercased())
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    Text(ATHLTHLocalization.choose(english: "No clubs yet", norwegian: "Ingen klubber ennå"))
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 0)
                if rows.count > 1 {
                    HStack(spacing: -6) {
                        ForEach(Array(rows.dropFirst().prefix(3))) { row in
                            ATHLTHProfileClubArtwork(row: row, size: 24)
                                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white, lineWidth: 1.5) }
                        }
                        Spacer(minLength: 8)
                        Text("+\(rows.count - 1)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
            .padding(10)
            .athlthProfileColumnCard()
        }
        .buttonStyle(.plain)
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "My clubs", norwegian: "Mine klubber"))
    }
}

/// Fetch fresh consent-filtered data when explicitly opening comparison.
struct ATHLTHProfileComparisonView: View {
    @EnvironmentObject private var social: SocialStore
    @Environment(\.dismiss) private var dismiss
    let owner: UUID
    let friend: SocialFriendProfile
    @State private var ownStats: SocialPerformanceStats?
    @State private var friendStats: SocialPerformanceStats?
    @State private var loading = true

    private var allowed: Bool {
        social.currentUserID == owner && social.isMutualFollow(friend.card.userID) &&
        !social.isMarketplaceCreatorBlocked(friend.card.userID) && social.privacy?.userID == owner
    }
    private struct ComparisonRow: Identifiable {
        let id: String
        let title: String
        let own: String
        let other: String
    }
    private var rows: [ComparisonRow] {
        guard allowed, let ownStats, let friendStats, let privacy = social.privacy,
              ATHLTHProfileAudience.friend.allows(privacy.profileVisibility) else { return [] }
        var values: [ComparisonRow] = []
        if ATHLTHProfileAudience.friend.permits(privacy.runningPRsVisibility, enabled: privacy.shareRunningPRs, settings: privacy),
           let own = ownStats.fastest5KSeconds, let other = friendStats.fastest5KSeconds,
           own.isFinite, other.isFinite, own > 0, other > 0 {
            values.append(.init(id: "5k", title: "5 km", own: time(own), other: time(other)))
        }
        if ATHLTHProfileAudience.friend.permits(privacy.performanceStatsVisibility, enabled: privacy.shareWorkoutTotals, settings: privacy),
           let own = ownStats.totalWorkoutCount, let other = friendStats.totalWorkoutCount {
            values.append(.init(id: "workouts", title: ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter"), own: own.formatted(), other: other.formatted()))
        }
        if ATHLTHProfileAudience.friend.permits(privacy.runningPRsVisibility, enabled: privacy.shareRunningPRs, settings: privacy) {
            for (id, title, own, other) in [
                ("1k", "1 km", ownStats.fastest1KSeconds, friendStats.fastest1KSeconds),
                ("marathon", ATHLTHLocalization.choose(english: "Marathon", norwegian: "Maraton"), ownStats.fastestMarathonSeconds, friendStats.fastestMarathonSeconds)
            ] {
                if let own, let other, own.isFinite, other.isFinite, own > 0, other > 0 {
                    values.append(.init(id: id, title: title, own: time(own), other: time(other)))
                }
            }
        }
        if ATHLTHProfileAudience.friend.permits(privacy.performanceStatsVisibility, enabled: privacy.shareWorkoutTotals, settings: privacy) {
            if let own = ownStats.totalTrainingSeconds, let other = friendStats.totalTrainingSeconds,
               own.isFinite, other.isFinite, own >= 0, other >= 0 {
                values.append(.init(id: "duration", title: ATHLTHLocalization.choose(english: "Training time", norwegian: "Treningstid"),
                                    own: ATHLTHWorkoutSummaryEngine.durationText(own), other: ATHLTHWorkoutSummaryEngine.durationText(other)))
            }
        }
        return values
    }
    var body: some View {
        List {
            if loading {
                ProgressView()
            } else if rows.isEmpty {
                ContentUnavailableView(ATHLTHLocalization.choose(english: "No comparable shared data", norwegian: "Ingen sammenlignbare delte data"), systemImage: "lock")
            } else {
                ForEach(rows) { row in
                    Section(row.title) {
                        LabeledContent(ATHLTHLocalization.choose(english: "You", norwegian: "Deg"), value: row.own)
                        LabeledContent(friend.card.resolvedName, value: row.other)
                    }
                }
            }
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "Shared results", norwegian: "Delte resultater"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
            }
        }
        .task(id: allowed) {
            ownStats = nil; friendStats = nil
            guard allowed else { loading = false; return }
            loading = true
            async let own = social.loadFriendProfile(owner)
            async let other = social.loadFriendProfile(friend.card.userID)
            let (mine, theirs) = await (own, other)
            guard allowed, !Task.isCancelled else { return }
            ownStats = mine?.performance
            friendStats = theirs?.performance
            loading = false
        }
    }
    private func time(_ seconds: Double) -> String {
        guard let rounded = Int(exactly: seconds.rounded()) else { return "—" }
        return String(format: "%d:%02d", rounded / 60, rounded % 60)
    }
}


struct ATHLTHProfileTopRow: Identifiable {
    let id: String
    let title: String
    let count: Int
}

struct ATHLTHProfileTopFiveCard: View {
    let rows: [ATHLTHProfileTopRow]
    var body: some View {
        let top = Array(rows.prefix(3))
        let highest = max(1, top.map(\.count).max() ?? 1)
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHProfileColumnHeader(title: ATHLTHProfileSharedSection.mostTrained.title, icon: "flame.fill")
            if top.isEmpty {
                Text(ATHLTHLocalization.choose(english: "No workouts yet", norwegian: "Ingen økter ennå"))
                    .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ForEach(Array(top.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.caption2.weight(index == 0 ? .bold : .medium))
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(ATHLTHPlanDesign.accentInk.opacity(0.12))
                                Capsule()
                                    .fill(ATHLTHPlanDesign.accentInk.opacity(index == 0 ? 1 : 0.55))
                                    .frame(width: proxy.size.width * CGFloat(item.count) / CGFloat(highest))
                            }
                        }
                        .frame(height: 4)
                        Text(item.count.formatted())
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.title)
                .accessibilityValue(item.count.formatted())
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .athlthProfileColumnCard()
    }
}

/// Shared heading for the three profile columns.
struct ATHLTHProfileColumnHeader: View {
    let title: String
    let icon: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 26, height: 26)
                .background(ATHLTHPlanDesign.accentInk.opacity(0.11), in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

extension View {
    /// Equal-height column card. The shadow is drawn from the background shape
    /// only, so scrolling does not re-render a shadow around the card content.
    func athlthProfileColumnCard() -> some View {
        frame(maxWidth: .infinity, minHeight: 232, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(ATHLTHTrainDesign.paper)
                    .shadow(color: ATHLTHPlanDesign.accentInk.opacity(0.09), radius: 8, y: 4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.22), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
    }
}
