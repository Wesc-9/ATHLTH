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
        case .gear: return ATHLTHLocalization.choose(english: "My gear", norwegian: "My gear")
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

struct ATHLTHProfileLayoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ATHLTHProfileLayout
    let save: (ATHLTHProfileLayout) -> Void
    init(layout: ATHLTHProfileLayout, save: @escaping (ATHLTHProfileLayout) -> Void) {
        _draft = State(initialValue: .init(order: layout.sections, hidden: layout.hidden))
        self.save = save
    }
    var body: some View {
        List {
            Section {
                ForEach(draft.order) { section in
                    Button {
                        if draft.hidden.contains(section) { draft.hidden.remove(section) }
                        else { draft.hidden.insert(section) }
                    } label: {
                        HStack {
                            Text(section.title)
                            Spacer()
                            Image(systemName: draft.hidden.contains(section) ? "eye.slash" : "eye")
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(minHeight: 44)
                    }
                    .accessibilityValue(draft.hidden.contains(section)
                        ? ATHLTHLocalization.choose(english: "Hidden", norwegian: "Skjult")
                        : ATHLTHLocalization.choose(english: "Visible", norwegian: "Synlig"))
                }
                .onMove { draft.order.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text(ATHLTHLocalization.choose(english: "Only changes your own view. Achievements and training cards are grouped. Sharing is controlled separately in Privacy.", norwegian: "Endrer bare din egen visning. Utmerkelser og treningskort grupperes. Deling styres separat under Personvern."))
            }
            Button(ATHLTHLocalization.choose(english: "Reset layout", norwegian: "Tilbakestill oppsett")) { draft = .init() }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(ATHLTHLocalization.choose(english: "Customize profile", norwegian: "Tilpass profil"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) { save(draft); dismiss() }
            }
        }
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

struct ATHLTHProfileLink: Identifiable, Equatable {
    let id: UUID
    var url: URL {
        // Only an identifier is shared; the visitor must authenticate and pass RLS.
        URL(string: "athlth://profile/\(id.uuidString.lowercased())")!
    }
    static func parse(_ url: URL) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "athlth", parts.host?.lowercased() == "profile",
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil, parts.port == nil,
              let id = UUID(uuidString: String(parts.path.dropFirst())), parts.path.first == "/" else { return nil }
        return .init(id: id)
    }
}

struct ATHLTHProfileShareView: View {
    let link: ATHLTHProfileLink
    @State private var qr: CGImage?
    var body: some View {
        VStack(spacing: 18) {
            if let qr {
                Image(decorative: qr, scale: 1)
                    .interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth: 220).padding(16).background(.white, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Profile QR code", norwegian: "Profilens QR-kode"))
            }
            ShareLink(item: link.url) {
                Label(ATHLTHLocalization.choose(english: "Share profile link", norwegian: "Del profillenke"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            Text(ATHLTHLocalization.choose(english: "Opens in ATHLTH. Your privacy settings still apply.", norwegian: "Åpnes i ATHLTH. Personverninnstillingene dine gjelder fortsatt."))
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .navigationTitle(ATHLTHLocalization.choose(english: "Share profile", norwegian: "Del profil"))
        .task(id: link.id) {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(link.url.absoluteString.utf8)
            if let output = filter.outputImage {
                qr = CIContext().createCGImage(output, from: output.extent)
            }
        }
    }
}

/// Preview is a projection of the current privacy settings, not a request
/// made with the owner's elevated permissions on behalf of a visitor.
struct ATHLTHProfileAudiencePreview: View {
    let name: String
    let username: String
    let bio: String?
    let privacy: SocialPrivacySettings?
    let stats: ProfilePerformanceStats?
    let gear: [ProfileGearItem]
    let trophies: [TrophyProgressItem]
    @State private var audience: ATHLTHProfileAudience = .friend
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker(ATHLTHLocalization.choose(english: "View as", norwegian: "Se som"), selection: $audience) {
                    ForEach(ATHLTHProfileAudience.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 10) {
                    Text(name).font(.title2.bold())
                    Text(username.isEmpty ? "" : "@\(username)").font(.subheadline)
                    if audience == .owner || audience.allows(privacy?.profileVisibility ?? "private") {
                        if let bio, !bio.isEmpty { Text(bio).font(.subheadline) }
                        if permits(privacy?.performanceStatsVisibility, privacy?.shareWorkoutTotals),
                           let stats {
                            HStack {
                                ATHLTHProfileHeroStat(value: stats.totalWorkoutCount.formatted(), title: ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter"), icon: "figure.run")
                                ATHLTHProfileHeroStat(value: (stats.totalRunningDistanceMeters / 1000).formatted(.number.precision(.fractionLength(1))), title: ATHLTHLocalization.choose(english: "Total km", norwegian: "Km totalt"), icon: "chart.bar")
                            }
                        }
                    }
                }
                .foregroundStyle(.white).padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 22))
                if audience != .owner && !audience.allows(privacy?.profileVisibility ?? "private") {
                    ContentUnavailableView(ATHLTHLocalization.choose(english: "Profile restricted", norwegian: "Begrenset profil"), systemImage: "lock.fill", description: Text(ATHLTHLocalization.choose(english: "Details are hidden from this audience.", norwegian: "Detaljer er skjult for denne gruppen.")))
                } else {
                    if permits(privacy?.runningPRsVisibility, privacy?.shareRunningPRs), let stats {
                        previewRow(ATHLTHLocalization.choose(english: "Running records", norwegian: "Løperekorder"), "figure.run",
                                   stats.fastestFiveKilometers.map { $0.duration.formatted(.number.precision(.fractionLength(0))) + " s · 5 km" })
                    }
                    if permits(privacy?.strengthPRsVisibility, privacy?.shareStrengthPRs) {
                        previewRow(ATHLTHLocalization.choose(english: "Strength records", norwegian: "Styrkerekorder"), "dumbbell.fill", nil)
                    }
                    if permits(privacy?.recentActivityVisibility, privacy?.shareRecentActivity) {
                        previewRow(ATHLTHLocalization.choose(english: "Published workouts", norwegian: "Publiserte økter"), "figure.run", nil)
                    }
                    if permits(privacy?.gearVisibility, privacy?.shareGear) {
                        ForEach(gear.filter(\.isFeatured)) { item in previewRow(item.name, "shoeprints.fill", nil) }
                    }
                    if permits(privacy?.trophyCabinetVisibility, privacy?.shareTrophyCabinet) {
                        ForEach(trophies.filter { !$0.isPrivateGoalAward }) { item in
                            previewRow(item.title, item.systemImage, nil)
                        }
                    }
                    if audience == .owner {
                        previewRow(ATHLTHLocalization.choose(english: "Private training profile", norwegian: "Privat treningsprofil"), "lock.fill", nil)
                    }
                }
                Text(ATHLTHLocalization.choose(english: "Visibility preview. Published content may differ until sync is complete; individual posts keep their own audience.", norwegian: "Forhåndsvisning av synlighet. Publisert innhold kan avvike før synkronisering; hver økt beholder sitt eget publikum."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .background(ATHLTHPlanDesign.canvas)
        .navigationTitle(ATHLTHLocalization.choose(english: "View profile as", norwegian: "Se profilen som"))
    }
    private func permits(_ scope: String?, _ enabled: Bool?) -> Bool {
        audience.permits(scope ?? "private", enabled: enabled == true, settings: privacy)
    }
    private func previewRow(_ title: String, _ icon: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.headline)
            if let value { Text(value).font(.subheadline.monospacedDigit()) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 16))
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

enum ATHLTHProfileSharedHistory {
    /// Time only counts where both participants had verified recordings
    /// running simultaneously. Remote independent starts are not guessed.
    static func overlapSeconds(sessions: [SocialWorkoutSessionRecord], participants: [SocialWorkoutParticipantRecord], owner: UUID, friend: UUID) -> TimeInterval {
        let ids = Set(sessions.map(\.id))
        let rows = Dictionary(grouping: participants.filter { ids.contains($0.sessionID) &&
            ($0.state == .accepted || $0.state == .creator) }, by: \.sessionID)
        return sessions.reduce(0) { sum, session in
            guard let mine = rows[session.id]?.first(where: { $0.userID == owner }),
                  let theirs = rows[session.id]?.first(where: { $0.userID == friend }),
                  let mineStart = mine.workoutStartedAt, let mineEnd = mine.workoutFinishedAt,
                  let theirStart = theirs.workoutStartedAt, let theirEnd = theirs.workoutFinishedAt,
                  mineEnd >= mineStart, theirEnd >= theirStart else { return sum }
            let seconds = min(mineEnd, theirEnd).timeIntervalSince(max(mineStart, theirStart))
            return seconds.isFinite ? sum + max(0, seconds) : sum
        }
    }

    static func completedTogether(sessions: [SocialWorkoutSessionRecord], participants: [SocialWorkoutParticipantRecord], owner: UUID, friend: UUID) -> [SocialWorkoutSessionRecord] {
        guard owner != friend else { return [] }
        let completed = participants.filter {
            ($0.userID == owner || $0.userID == friend) &&
            ($0.state == .accepted || $0.state == .creator) &&
            $0.workoutFinishedAt != nil
        }
        let bySession = Dictionary(grouping: completed, by: \.sessionID)
        return sessions.filter { session in
            session.status == .completed &&
            Set((bySession[session.id] ?? []).map(\.userID)).isSuperset(of: [owner, friend])
        }.sorted { $0.startedAt > $1.startedAt }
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

struct ATHLTHProfileSharingEditor: View {
    let owner: UUID
    @State private var hidden: Set<String>?
    @State private var saving = false
    @State private var failed = false
    @State private var request = UUID()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let hidden {
                Section {
                    ForEach(ATHLTHProfileSharedSection.allCases) { section in
                        Toggle(isOn: Binding(get: { !hidden.contains(section.rawValue) }, set: { visible in
                            Task { await save(visible, section: section) }
                        })) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(section.title)
                                Text(section == .mostTrained
                                     ? ATHLTHLocalization.choose(english: "Friends and public", norwegian: "Venner og offentlig")
                                     : ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(saving)
                    }
                } footer: {
                    Text(ATHLTHLocalization.choose(english: "Your overall profile and content privacy still applies. Hiding a profile card does not remove previously published posts from the feed.", norwegian: "Personvern for selve profilen og innholdet gjelder fortsatt. Å skjule et profilkort fjerner ikke tidligere publiserte innlegg fra feeden."))
                }
            } else if !failed {
                ProgressView()
            }
            if failed {
                Section {
                    Text(ATHLTHLocalization.choose(english: "Could not synchronize profile visibility.", norwegian: "Kunne ikke synkronisere synlighet for profilen."))
                    Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen")) { Task { await load() } }
                }
            }
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "Profile visibility", norwegian: "Synlighet på profil"))
        .toolbar { ToolbarItem(placement: .confirmationAction) {
            Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
        } }
        .task(id: owner) { await load() }
        .refreshable { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
    }

    @MainActor private func load() async {
        guard !saving else { return }
        let token = UUID()
        request = token
        do {
            let loaded = try await ATHLTHSharedProfileService.hiddenSections(owner: owner)
            guard !Task.isCancelled, request == token, !saving else { return }
            hidden = loaded
            failed = false
        } catch {
            guard !Task.isCancelled, request == token, !saving else { return }
            failed = true
        }
    }

    @MainActor private func save(_ visible: Bool, section: ATHLTHProfileSharedSection) async {
        guard !saving else { return }
        request = UUID()
        saving = true
        defer { saving = false }
        do {
            try await ATHLTHSharedProfileService.setVisible(visible, section: section, owner: owner)
            hidden = try await ATHLTHSharedProfileService.hiddenSections(owner: owner)
            failed = false
        } catch { failed = true }
    }
}
