import Foundation
import Supabase
import SwiftUI
import UIKit

enum OfficialRunningChallengeKind: String, Codable, CaseIterable, Identifiable {
    case distance
    case sessions
    case minutes
    case streak

    var id: String { rawValue }

    var title: String {
        switch self {
        case .distance: return ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
        case .sessions: return "Run / walk sessions"
        case .minutes: return "Run / walk time"
        case .streak: return ATHLTHLocalization.choose(english: "Consecutive run / walk days", norwegian: "Løpe- eller gådager på rad")
        }
    }

    var icon: String {
        switch self {
        case .distance: return "figure.run"
        case .sessions: return "checkmark.circle.fill"
        case .minutes: return "clock.fill"
        case .streak: return "flame.fill"
        }
    }

    func targetText(_ target: Double) -> String {
        switch self {
        case .distance:
            return target == target.rounded()
                ? "\(Int(target)) km"
                : String(format: "%.1f km", target)
        case .sessions:
            return "\(Int(target.rounded())) " + ATHLTHLocalization.choose(english: "workouts", norwegian: "økter")
        case .minutes:
            return "\(Int(target.rounded())) min"
        case .streak:
            return "\(Int(target.rounded())) " + ATHLTHLocalization.choose(english: "consecutive days", norwegian: "dager på rad")
        }
    }

    var targetLabel: String {
        switch self {
        case .distance: return "Target distance (km)"
        case .sessions: return "Number of run / walk workouts"
        case .minutes: return "Run / walk minutes"
        case .streak: return "Run / walk days"
        }
    }
}


struct OfficialWeeklyChallengeAppearance: Codable, Hashable {
    var textColorHex: String = "#FFFFFF"
    var secondaryTextColorHex: String = "#FFFFFF"
    var showTextShadow: Bool = true
    var shadowOpacity: Double = 0.72
    var showTextBackdrop: Bool = true
    var backdropOpacity: Double = 0.30
    var showImageOverlay: Bool = false
    var imageOverlayOpacity: Double = 0.22
    var showBadge: Bool = true
    var showMetadata: Bool = true
    var showSubtitle: Bool = true
    var preserveOriginalImageColors: Bool = true

    enum CodingKeys: String, CodingKey {
        case textColorHex = "text_color_hex"
        case secondaryTextColorHex = "secondary_text_color_hex"
        case showTextShadow = "show_text_shadow"
        case shadowOpacity = "shadow_opacity"
        case showTextBackdrop = "show_text_backdrop"
        case backdropOpacity = "backdrop_opacity"
        case showImageOverlay = "show_image_overlay"
        case imageOverlayOpacity = "image_overlay_opacity"
        case showBadge = "show_badge"
        case showMetadata = "show_metadata"
        case showSubtitle = "show_subtitle"
        case preserveOriginalImageColors = "preserve_original_image_colors"
    }

    static let defaultStyle = Self()

    var resolvedShadowOpacity: Double {
        min(max(shadowOpacity, 0), 1)
    }

    var resolvedBackdropOpacity: Double {
        min(max(backdropOpacity, 0), 0.75)
    }

    var resolvedImageOverlayOpacity: Double {
        min(max(imageOverlayOpacity, 0), 0.75)
    }


    var readableTextBackdropColor: Color {
        guard showTextBackdrop else {
            return .clear
        }

        let useLightSurface =
            Self.perceivedLuminance(
                of: textColorHex
            ) < 0.46

        let minimumOpacity =
            useLightSurface
                ? 0.76
                : 0.38

        return (
            useLightSurface
                ? Color.white
                : Color.black
        )
        .opacity(
            max(
                resolvedBackdropOpacity,
                minimumOpacity
            )
        )
    }

    private static func perceivedLuminance(
        of hex: String
    ) -> Double {
        let cleaned =
            hex
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .replacingOccurrences(
                    of: "#",
                    with: ""
                )

        guard cleaned.count == 6 ||
              cleaned.count == 8
        else {
            return 1
        }

        var raw: UInt64 = 0
        guard Scanner(
            string: cleaned
        ).scanHexInt64(&raw)
        else {
            return 1
        }

        if cleaned.count == 8 {
            raw >>= 8
        }

        let red =
            Double(
                (raw >> 16) & 0xFF
            ) / 255
        let green =
            Double(
                (raw >> 8) & 0xFF
            ) / 255
        let blue =
            Double(
                raw & 0xFF
            ) / 255

        return
            0.2126 * red +
            0.7152 * green +
            0.0722 * blue
    }
}

extension Color {
    init(athlthHex value: String) {
        let cleaned = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")

        var raw: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&raw)

        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double

        switch cleaned.count {
        case 8:
            red = Double((raw >> 24) & 0xFF) / 255
            green = Double((raw >> 16) & 0xFF) / 255
            blue = Double((raw >> 8) & 0xFF) / 255
            alpha = Double(raw & 0xFF) / 255
        case 6:
            red = Double((raw >> 16) & 0xFF) / 255
            green = Double((raw >> 8) & 0xFF) / 255
            blue = Double(raw & 0xFF) / 255
            alpha = 1
        default:
            red = 1
            green = 1
            blue = 1
            alpha = 1
        }

        self.init(
            .sRGB,
            red: red,
            green: green,
            blue: blue,
            opacity: alpha
        )
    }

    var athlthHexString: String {
        let uiColor = UIColor(self)
        var red: CGFloat = 1
        var green: CGFloat = 1
        var blue: CGFloat = 1
        var alpha: CGFloat = 1

        guard uiColor.getRed(
            &red,
            green: &green,
            blue: &blue,
            alpha: &alpha
        ) else {
            return "#FFFFFF"
        }

        return String(
            format: "#%02X%02X%02X",
            Int(round(red * 255)),
            Int(round(green * 255)),
            Int(round(blue * 255))
        )
    }
}

struct OfficialWeeklyChallenge: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var subtitle: String
    var kind: OfficialRunningChallengeKind
    var targetValue: Double
    var startsAt: Date
    var endsAt: Date
    var heroAsset: String
    var source: String
    var createdBy: UUID?
    var createdAt: Date
    var updatedAt: Date
    var appearance: OfficialWeeklyChallengeAppearance?

    var resolvedAppearance: OfficialWeeklyChallengeAppearance {
        appearance ?? .defaultStyle
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case subtitle
        case kind
        case targetValue = "target_value"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case heroAsset = "hero_asset"
        case source
        case createdBy = "created_by"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case appearance
    }

    var isActive: Bool {
        startsAt <= Date() && endsAt > Date()
    }

    var isUpcoming: Bool {
        startsAt > Date()
    }
}

struct OfficialWeeklyChallengeParticipant: Codable, Hashable {
    let challengeID: UUID
    let userID: UUID
    let joinedAt: Date
    let completedAt: Date?
    let completionValue: Double?

    enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case userID = "user_id"
        case joinedAt = "joined_at"
        case completedAt = "completed_at"
        case completionValue = "completion_value"
    }
}

/// Shared countdown for the official weekly card and challenge details.
/// Uses the exact end instant rather than Calendar.day, which displays
/// "0 days" while there are still many hours left.
enum OfficialWeeklyChallengeCountdown {
    static func remaining(
        until endsAt: Date,
        now: Date = Date(),
        norwegian: Bool = ATHLTHLocalization.isNorwegian
    ) -> String {
        let remainingSeconds = endsAt.timeIntervalSince(now)
        guard remainingSeconds > 0 else {
            return norwegian ? "Avsluttet" : "Ended"
        }

        if remainingSeconds < 3600 {
            let minutes = max(Int(remainingSeconds / 60), 1)
            return norwegian
                ? "\(minutes) \(minutes == 1 ? "minutt" : "minutter") igjen"
                : "\(minutes) \(minutes == 1 ? "minute" : "minutes") left"
        }

        let totalHours = Int(remainingSeconds / 3600)
        let days = totalHours / 24
        if days == 0 {
            return norwegian
                ? "\(totalHours) \(totalHours == 1 ? "time" : "timer") igjen"
                : "\(totalHours) \(totalHours == 1 ? "hour" : "hours") left"
        }

        if norwegian {
            return "\(days) \(days == 1 ? "dag" : "dager") igjen"
        }

        return "\(days) \(days == 1 ? "day" : "days") left"
    }
}

struct OfficialWeeklyChallengeAIDraft: Codable, Hashable {
    let title: String
    let subtitle: String
    let kind: OfficialRunningChallengeKind
    let targetValue: Double
}

private struct OfficialWeeklyChallengeAIRequest: Encodable {
    let startDate: String
    let endDate: String
    let previousTitles: [String]
    let notes: String
}

private struct OfficialWeeklyChallengeCoverRequest: Encodable {
    let challengeId: UUID
}

private struct OfficialWeeklyChallengeCoverResponse: Decodable {
    let generated: Bool
    let heroAsset: String?
    let reason: String?
}

private struct OfficialWeeklyChallengeWrite: Encodable {
    let id: UUID
    let title: String
    let subtitle: String
    let kind: String
    let targetValue: Double
    let startsAt: Date
    let endsAt: Date
    let heroAsset: String
    let source: String
    let createdBy: UUID
    let createdAt: Date
    let updatedAt: Date
    let appearance: OfficialWeeklyChallengeAppearance

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case subtitle
        case kind
        case targetValue = "target_value"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case heroAsset = "hero_asset"
        case source
        case createdBy = "created_by"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case appearance
    }
}

private struct OfficialWeeklyChallengeParticipantWrite: Encodable {
    let challengeID: UUID
    let userID: UUID
    let joinedAt: Date

    enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case userID = "user_id"
        case joinedAt = "joined_at"
    }
}

private struct OfficialWeeklyChallengeShiftParams: Encodable {
    let after: Date

    enum CodingKeys: String, CodingKey {
        case after = "p_after"
    }
}

private struct OfficialWeeklyChallengeHorizonParams: Encodable {
    let weeksAhead: Int

    enum CodingKeys: String, CodingKey {
        case weeksAhead = "p_weeks_ahead"
    }
}

private struct OfficialWeeklyChallengeCompletionUpdate: Encodable {
    let completedAt: Date?
    let completionValue: Double

    enum CodingKeys: String, CodingKey {
        case completedAt = "completed_at"
        case completionValue = "completion_value"
    }
}

/// List availability is separate from participant and schedule maintenance.
enum OfficialWeeklyChallengeReadState: Equatable {
    case idle, loading, loaded, failed

    var message: String {
        switch self {
        case .idle, .loading:
            return ATHLTHLocalization.choose(english: "Checking for this week's challenge…", norwegian: "Sjekker ukens utfordring…")
        case .loaded:
            return ATHLTHLocalization.choose(english: "The next official challenge appears here when published.", norwegian: "Neste offisielle utfordring vises her når den er publisert.")
        case .failed:
            return ATHLTHLocalization.choose(english: "Couldn't load this week's challenge.", norwegian: "Kunne ikke hente ukens utfordring.")
        }
    }

    static func shouldReuseList(lastRefresh: Date?, now: Date, force: Bool) -> Bool {
        guard !force, let lastRefresh else { return false }
        let age = now.timeIntervalSince(lastRefresh)
        return age >= 0 && age < 180
    }
}

@MainActor
final class OfficialWeeklyChallengeStore: ObservableObject {
    @Published private(set) var challenges: [OfficialWeeklyChallenge] = []
    @Published private(set) var participants: [OfficialWeeklyChallengeParticipant] = []
    @Published private(set) var isLoading = false
    @Published private(set) var readState: OfficialWeeklyChallengeReadState = .idle
    @Published private(set) var isGeneratingAI = false
    @Published private(set) var isGeneratingCover = false
    @Published var errorMessage: String?

    private let client: SupabaseClient
    private var lastRefreshAt: Date?
    private var refreshOwner: UUID?
    private var refreshGeneration = UUID()

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    var activeChallenge: OfficialWeeklyChallenge? {
        challenges
            .filter(\.isActive)
            .sorted { $0.startsAt < $1.startsAt }
            .first
    }

    var upcomingChallenges: [OfficialWeeklyChallenge] {
        challenges
            .filter(\.isUpcoming)
            .sorted { $0.startsAt < $1.startsAt }
    }

    var currentAndUpcoming: [OfficialWeeklyChallenge] {
        challenges
            .filter { $0.endsAt > Date() }
            .sorted { $0.startsAt < $1.startsAt }
    }

    func refresh(
        force: Bool = false,
        ensureYearAheadSchedule: Bool = true
    ) async {
        let owner = client.auth.currentUser?.id
        if refreshOwner != owner {
            refreshOwner = owner
            refreshGeneration = UUID()
            lastRefreshAt = nil
            isLoading = false
            challenges = []
            participants = []
            readState = .idle
            errorMessage = nil
        }

        guard let owner else {
            await OfficialWeeklyChallengeReminderScheduler.reconcile(
                challenge: nil, joined: false, completed: true
            )
            return
        }

        if OfficialWeeklyChallengeReadState.shouldReuseList(
            lastRefresh: lastRefreshAt, now: Date(), force: force
        ) { return }

        guard !isLoading else { return }
        let generation = UUID()
        refreshGeneration = generation
        isLoading = true
        if challenges.isEmpty { readState = .loading }
        defer {
            if refreshGeneration == generation {
                isLoading = false
                if readState == .loading { readState = .idle }
            }
        }

        func isCurrent() -> Bool {
            !Task.isCancelled && refreshGeneration == generation &&
                client.auth.currentUser?.id == owner
        }

        do {
            // The published challenge list is the first network result the
            // hero needs. Never wait for all participant rows or a 52-week RPC.
            let loaded: [OfficialWeeklyChallenge] = try await client
                .from("official_weekly_challenges")
                .select()
                .order("starts_at", ascending: true)
                .execute()
                .value
            guard isCurrent() else { return }
            challenges = loaded
            readState = .loaded
            errorMessage = nil
        } catch {
            guard isCurrent() else { return }
            readState = .failed
            errorMessage = error.localizedDescription
            return
        }

        // Keep maintenance and participant loading independent of first paint.
        // A newly generated challenge can appear after the initial read.
        async let participantQuery: [OfficialWeeklyChallengeParticipant] = client
            .from("official_weekly_challenge_participants")
            .select()
            .execute()
            .value

        if ensureYearAheadSchedule {
            await maintainYearAheadSchedule()
            guard isCurrent() else { return }
            do {
                let updated: [OfficialWeeklyChallenge] = try await client
                    .from("official_weekly_challenges")
                    .select()
                    .order("starts_at", ascending: true)
                    .execute()
                    .value
                guard isCurrent() else { return }
                challenges = updated
            } catch {
                guard isCurrent() else { return }
                // Keep the usable first result if the follow-up read fails.
            }
        }

        do {
            var resolvedParticipants = try await participantQuery
            guard isCurrent() else { return }
            let visibleChallenge = activeChallenge ?? upcomingChallenges.first
            var autoEnrollmentError: String?
            if let visibleChallenge,
               !resolvedParticipants.contains(where: {
                   $0.challengeID == visibleChallenge.id && $0.userID == owner
               }) {
                do {
                    let enrolled: OfficialWeeklyChallengeParticipant = try await client
                        .from("official_weekly_challenge_participants")
                        .upsert(
                            OfficialWeeklyChallengeParticipantWrite(
                                challengeID: visibleChallenge.id,
                                userID: owner,
                                joinedAt: Date()
                            )
                        )
                        .select()
                        .single()
                        .execute()
                        .value
                    resolvedParticipants.append(enrolled)
                } catch {
                    autoEnrollmentError = error.localizedDescription
                }
            }
            guard isCurrent() else { return }
            participants = resolvedParticipants
            lastRefreshAt = Date()
            errorMessage = autoEnrollmentError
            let active = activeChallenge
            let ownEntry = active.flatMap { currentParticipant(for: $0.id) }
            await OfficialWeeklyChallengeReminderScheduler.reconcile(
                challenge: active, joined: ownEntry != nil,
                completed: ownEntry?.completedAt != nil
            )
        } catch {
            guard isCurrent() else { return }
            // A participant failure must not hide a successfully loaded hero.
            errorMessage = error.localizedDescription
        }
    }

    func maintainYearAheadSchedule() async {
        guard client.auth.currentUser != nil else {
            return
        }

        do {
            try await client
                .rpc(
                    "ensure_official_weekly_challenge_horizon",
                    params:
                        OfficialWeeklyChallengeHorizonParams(
                            weeksAhead: 52
                        )
                )
                .execute()
        } catch {
            // The challenge list itself remains usable if the maintenance
            // RPC is temporarily unavailable. A later refresh retries it.
        }
    }

    func participantCount(for challengeID: UUID) -> Int {
        participants.filter { $0.challengeID == challengeID }.count
    }

    func completedCount(for challengeID: UUID) -> Int {
        participants.filter {
            $0.challengeID == challengeID &&
            $0.completedAt != nil
        }.count
    }

    func participantIDs(for challengeID: UUID) -> [UUID] {
        participants
            .filter { $0.challengeID == challengeID }
            .sorted { $0.joinedAt < $1.joinedAt }
            .map(\.userID)
    }

    func friendStanding(for challengeID: UUID, friends: Set<UUID>) -> (rank: Int, total: Int)? {
        guard let owner = client.auth.currentUser?.id, refreshOwner == owner,
              let me = currentParticipant(for: challengeID) else { return nil }
        let peers = participants.filter {
            $0.challengeID == challengeID && $0.userID != owner && friends.contains($0.userID)
        }
        guard !peers.isEmpty else { return nil }
        let rank = CommunityOverviewPolicy.friendRank(score: me.completionValue ?? 0,
                                                        others: peers.map { $0.completionValue ?? 0 })
        return (rank, peers.count + 1)
    }

    func rank(for challengeID: UUID) -> Int? {
        guard let userID = client.auth.currentUser?.id else { return nil }

        let ranked = participants
            .filter { $0.challengeID == challengeID }
            .sorted {
                ($0.completionValue ?? 0) >
                ($1.completionValue ?? 0)
            }

        guard let index = ranked.firstIndex(
            where: { $0.userID == userID }
        ) else {
            return nil
        }

        return index + 1
    }

    func leadingParticipants(
        for challengeID: UUID,
        limit: Int = 5
    ) -> [OfficialWeeklyChallengeParticipant] {
        Array(
            participants
                .filter { $0.challengeID == challengeID }
                .sorted {
                    ($0.completionValue ?? 0) >
                    ($1.completionValue ?? 0)
                }
                .prefix(max(limit, 0))
        )
    }

    func isJoined(_ challengeID: UUID) -> Bool {
        guard let userID = client.auth.currentUser?.id else { return false }

        return participants.contains {
            $0.challengeID == challengeID &&
            $0.userID == userID
        }
    }

    func isCompleted(_ challengeID: UUID) -> Bool {
        currentParticipant(for: challengeID)?.completedAt != nil
    }

    func completionValue(for challengeID: UUID) -> Double? {
        currentParticipant(for: challengeID)?.completionValue
    }

    func completionDate(for challengeID: UUID) -> Date? {
        currentParticipant(for: challengeID)?.completedAt
    }

    private func currentParticipant(
        for challengeID: UUID
    ) -> OfficialWeeklyChallengeParticipant? {
        guard let userID = client.auth.currentUser?.id else { return nil }

        return participants.first {
            $0.challengeID == challengeID &&
            $0.userID == userID
        }
    }

    func syncCompletionState(
        workouts: [WorkoutSummary]
    ) async {
        guard let userID = client.auth.currentUser?.id else { return }

        let joinedRows = participants.filter {
            $0.userID == userID &&
            $0.completedAt == nil
        }

        guard !joinedRows.isEmpty else { return }

        var didUpdate = false

        for row in joinedRows {
            guard let challenge = challenges.first(
                where: { $0.id == row.challengeID }
            ) else {
                continue
            }

            let value = OfficialWeeklyChallengeProgress.currentValue(
                challenge: challenge,
                workouts: workouts
            )
            let previous = row.completionValue ?? 0
            let completedAt: Date? =
                value >= challenge.targetValue
                    ? Date()
                    : nil

            guard abs(value - previous) > 0.0001 ||
                    completedAt != nil
            else {
                continue
            }

            do {
                try await client
                    .from("official_weekly_challenge_participants")
                    .update(
                        OfficialWeeklyChallengeCompletionUpdate(
                            completedAt: completedAt,
                            completionValue: value
                        )
                    )
                    .eq("challenge_id", value: challenge.id)
                    .eq("user_id", value: userID)
                    .execute()

                didUpdate = true

                if completedAt != nil {
                    // Do not leave an ending alert queued while the next
                    // participant refresh is still in flight.
                    await OfficialWeeklyChallengeReminderScheduler.reconcile(
                        challenge: nil,
                        joined: false,
                        completed: true
                    )
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if didUpdate {
            await refresh(force: true)
        }
    }

    func ensureParticipation(
        for challenge: OfficialWeeklyChallenge
    ) async {
        guard !isJoined(challenge.id) else { return }
        await join(challenge)
    }

    func join(_ challenge: OfficialWeeklyChallenge) async {
        guard let userID = client.auth.currentUser?.id else { return }

        do {
            try await client
                .from("official_weekly_challenge_participants")
                .upsert(
                    OfficialWeeklyChallengeParticipantWrite(
                        challengeID: challenge.id,
                        userID: userID,
                        joinedAt: Date()
                    )
                )
                .execute()

            await refresh(force: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func leave(_ challenge: OfficialWeeklyChallenge) async {
        guard let userID = client.auth.currentUser?.id else { return }

        do {
            try await client
                .from("official_weekly_challenge_participants")
                .delete()
                .eq("challenge_id", value: challenge.id)
                .eq("user_id", value: userID)
                .execute()

            await refresh(force: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func save(
        existing: OfficialWeeklyChallenge?,
        title: String,
        subtitle: String,
        kind: OfficialRunningChallengeKind,
        targetValue: Double,
        startsAt: Date,
        endsAt: Date,
        source: String,
        appearance: OfficialWeeklyChallengeAppearance = .defaultStyle
    ) async -> Bool {
        guard let currentUserID = client.auth.currentUser?.id else {
            errorMessage = "Sign in again to manage challenges."
            return false
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanTitle.isEmpty else {
            errorMessage = "Add a challenge title."
            return false
        }

        guard targetValue > 0 else {
            errorMessage = "Target must be greater than zero."
            return false
        }

        guard endsAt > startsAt else {
            errorMessage = "Challenge end must be after its start."
            return false
        }

        if let existing, existing.isActive {
            errorMessage = ATHLTHLocalization.choose(
                english: "The active weekly challenge is locked and cannot be edited.",
                norwegian: "Den aktive ukens challenge er låst og kan ikke endres."
            )
            return false
        }

        let now = Date()
        let challengeID = existing?.id ?? UUID()
        let previousHeroAsset = {
            let asset = existing?.heroAsset ?? ""
            return ["CommunityHero", "TrainHero", "HomeHero", "ProfileHero"].contains(asset)
                ? ""
                : asset
        }()
        let coverNeedsRefresh =
            existing == nil ||
            previousHeroAsset.isEmpty ||
            existing?.title != cleanTitle ||
            existing?.subtitle != cleanSubtitle ||
            existing?.kind != kind ||
            existing?.targetValue != targetValue

        let write = OfficialWeeklyChallengeWrite(
            id: challengeID,
            title: cleanTitle,
            subtitle: cleanSubtitle,
            kind: kind.rawValue,
            targetValue: targetValue,
            startsAt: startsAt,
            endsAt: endsAt,
            heroAsset: previousHeroAsset,
            source: source,
            createdBy: existing?.createdBy ?? currentUserID,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
            appearance: appearance
        )

        do {
            try await client
                .from("official_weekly_challenges")
                .upsert(write)
                .execute()

            await refresh(force: true)

            if coverNeedsRefresh {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await self.generateCover(
                        for: challengeID,
                        reportError: false
                    )
                }
            }

            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func delete(_ challenge: OfficialWeeklyChallenge) async -> Bool {
        guard !challenge.isActive else {
            errorMessage = ATHLTHLocalization.choose(
                english: "The active weekly challenge is locked and cannot be deleted.",
                norwegian: "Den aktive ukens challenge er låst og kan ikke slettes."
            )
            return false
        }

        do {
            try await client
                .from("official_weekly_challenges")
                .delete()
                .eq("id", value: challenge.id)
                .execute()

            await refresh(
                force: true,
                ensureYearAheadSchedule: false
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func shiftFutureChallengesForward(
        after challengeStart: Date
    ) async -> Bool {
        do {
            try await client
                .rpc(
                    "shift_official_weekly_challenges_forward",
                    params: OfficialWeeklyChallengeShiftParams(
                        after: challengeStart
                    )
                )
                .execute()

            await refresh(force: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func generateAI(
        startsAt: Date,
        endsAt: Date,
        notes: String = ""
    ) async -> OfficialWeeklyChallengeAIDraft? {
        isGeneratingAI = true
        defer { isGeneratingAI = false }

        let formatter = ISO8601DateFormatter()
        let request = OfficialWeeklyChallengeAIRequest(
            startDate: formatter.string(from: startsAt),
            endDate: formatter.string(from: endsAt),
            previousTitles: Array(
                challenges
                    .sorted { $0.startsAt > $1.startsAt }
                    .prefix(8)
                    .map(\.title)
            ),
            notes: notes
        )

        do {
            let draft: OfficialWeeklyChallengeAIDraft =
                try await client.functions.invoke(
                    "generate-weekly-running-challenge",
                    options: FunctionInvokeOptions(body: request)
                )

            errorMessage = nil
            return draft
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func generateCover(
        for challengeID: UUID,
        reportError: Bool = true
    ) async -> Bool {
        guard !isGeneratingCover else {
            return false
        }

        isGeneratingCover = true
        defer { isGeneratingCover = false }

        guard let challenge = challenges.first(where: { $0.id == challengeID }) else {
            if reportError {
                errorMessage = ATHLTHLocalization.choose(
                    english: "Challenge not found.",
                    norwegian: "Fant ikke challengen."
                )
            }
            return false
        }

        guard !challenge.isActive else {
            if reportError {
                errorMessage = ATHLTHLocalization.choose(
                    english: "The active weekly challenge is locked and its cover cannot be changed.",
                    norwegian: "Den aktive ukens challenge er låst og bildet kan ikke endres."
                )
            }
            return false
        }

        do {
            let response: OfficialWeeklyChallengeCoverResponse =
                try await client.functions.invoke(
                    "generate-weekly-challenge-cover",
                    options: FunctionInvokeOptions(
                        body: OfficialWeeklyChallengeCoverRequest(
                            challengeId: challengeID
                        )
                    )
                )

            if response.generated,
               response.heroAsset?.isEmpty == false {
                errorMessage = nil
                await refresh(force: true)
                return true
            }

            if reportError {
                errorMessage =
                    "The challenge was saved, but its Groq-directed cover could not be created."
            }

            return false
        } catch {
            if reportError {
                errorMessage = error.localizedDescription
            }
            return false
        }
    }

    func nextAvailableWindow() -> (Date, Date) {
        if let latestEnd = challenges.map(\.endsAt).max(),
           latestEnd > Date() {
            return (latestEnd, latestEnd.addingTimeInterval(7 * 86_400))
        }

        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current

        let start: Date
        if let interval = calendar.dateInterval(
            of: .weekOfYear,
            for: Date()
        ) {
            start = interval.end
        } else {
            start = calendar.startOfDay(
                for: Date().addingTimeInterval(86_400)
            )
        }

        return (start, start.addingTimeInterval(7 * 86_400))
    }
}

enum OfficialWeeklyChallengeProgress {
    static func currentValue(
        challenge: OfficialWeeklyChallenge,
        workouts: [WorkoutSummary]
    ) -> Double {
        let workouts = countedWorkouts(
            challenge: challenge,
            workouts: workouts
        )

        switch challenge.kind {
        case .distance:
            return workouts
                .compactMap(\.distanceMeters)
                .reduce(0, +) / 1_000

        case .sessions:
            return Double(workouts.count)

        case .minutes:
            return workouts.reduce(0) {
                $0 + ($1.duration / 60)
            }

        case .streak:
            return Double(longestActivityStreak(workouts))
        }
    }

    static func fraction(
        challenge: OfficialWeeklyChallenge,
        workouts: [WorkoutSummary]
    ) -> Double {
        guard challenge.targetValue > 0 else { return 0 }

        return min(
            max(
                currentValue(
                    challenge: challenge,
                    workouts: workouts
                ) / challenge.targetValue,
                0
            ),
            1
        )
    }

    static func valueText(
        challenge: OfficialWeeklyChallenge,
        workouts: [WorkoutSummary]
    ) -> String {
        let value = currentValue(
            challenge: challenge,
            workouts: workouts
        )

        switch challenge.kind {
        case .distance:
            return String(
                format: "%.1f / %.0f km",
                value,
                challenge.targetValue
            )

        case .sessions:
            return "\(Int(value.rounded(.down))) / \(Int(challenge.targetValue.rounded())) workouts"

        case .minutes:
            return "\(Int(value.rounded(.down))) / \(Int(challenge.targetValue.rounded())) min"

        case .streak:
            return "\(Int(value.rounded(.down))) / \(Int(challenge.targetValue.rounded())) days"
        }
    }

    static func countedWorkouts(
        challenge: OfficialWeeklyChallenge,
        workouts: [WorkoutSummary]
    ) -> [WorkoutSummary] {
        workouts
            .filter {
                ($0.activity == .running || $0.activity == .walking) &&
                $0.startDate >= challenge.startsAt &&
                $0.startDate < challenge.endsAt
            }
            .sorted { $0.startDate > $1.startDate }
    }

    private static func longestActivityStreak(
        _ workouts: [WorkoutSummary]
    ) -> Int {
        guard !workouts.isEmpty else { return 0 }

        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current

        let days = Array(
            Set(workouts.map { calendar.startOfDay(for: $0.startDate) })
        )
        .sorted()

        var best = 1
        var current = 1

        for index in 1..<days.count {
            let previous = days[index - 1]
            let day = days[index]
            let delta = calendar.dateComponents(
                [.day],
                from: previous,
                to: day
            ).day ?? 0

            if delta == 1 {
                current += 1
                best = max(best, current)
            } else if delta > 1 {
                current = 1
            }
        }

        return best
    }
}

private struct OfficialWeeklyCoverRecipe {
    let palette: String
    let scene: String
    let light: String
    let motif: String
    let energy: String
    let variant: Int

    init?(asset: String) {
        guard
            let components = URLComponents(string: asset),
            components.scheme == "athlth-cover",
            components.host == "v1"
        else {
            return nil
        }

        let values = Dictionary(
            uniqueKeysWithValues:
                (components.queryItems ?? []).map {
                    ($0.name, $0.value ?? "")
                }
        )

        palette = values["palette"] ?? "sage"
        scene = values["scene"] ?? "mountain"
        light = values["light"] ?? "daylight"
        motif = values["motif"] ?? "route"
        energy = values["energy"] ?? "steady"
        variant = Int(values["variant"] ?? "1") ?? 1
    }
}

private enum OfficialWeeklyNorwegianCopy {
    static func title(_ title: String) -> String {
        guard ATHLTHLocalization.isNorwegian else { return title }
        switch title {
        case "Distance Builder": return "Bygg distanse"
        case "Consistency Four": return "Fire økter"
        case "Time on Feet": return "Tid i bevegelse"
        case "Five-Day Flow": return "Fem dager på rad"
        case "Long Week": return "Lang uke"
        case "Easy Volume": return "Rolige minutter"
        case "Four Corners": return "Fire varierte økter"
        case "30K Week": return "30 km på en uke"
        case "Momentum Streak": return "Fire dager på rad"
        case "Endurance Minutes": return "Utholdenhetsminutter"
        case "Weekend Plus": return "Helgepluss"
        case "Run/Walk Five": return "Fem løpe- eller gåøkter"
        case "Progressive 40": return "40 km på en uke"
        case "Active 210": return "210 aktive minutter"
        case "Weekly Spark": return "Ukens aktivitetsrekke"
        case "Community 32": return "Fellesskapets 32 km"
        case "Winter Miles": return "Vinterkilometer"
        case "Easter Hunt": return "Påskejakten"
        case "Spring Reset": return "Vårstart"
        case "Midnight Sun": return "Midnattssol"
        case "Summer Streak": return "Sommerrekken"
        case "Back to Routine": return "Tilbake til rutinen"
        case "Autumn 40": return "40 km i høst"
        case "Black Week 50": return "50 km i Black Week"
        case "Advent Streak": return "Adventsrekken"
        case "Romjul Reset": return "Ny start i romjulen"
        case "New Year Kickoff": return "Nyttårsstart"
        case "Heart Run": return "Hjerteuka"
        case "17. mai Miles": return "17. mai-utfordringen"
        case "Halloween Night Run": return "Halloween-utfordringen"
        case "Christmas Run": return "Juleutfordringen"
        case "Finish Strong": return "Sterk avslutning"
        case "Fresh Start": return "Frisk start"
        case "Steady Four": return "Fire gode økter"
        case "Endurance Hours": return "Fire timer i bevegelse"
        case "Three-Day Rhythm": return "Tre dager på rad"
        case "Half Marathon Week": return "Halvmaratonuka"
        case "Community Distance Cup": return "Fellesskapets distansecup"
        case "Easy Ninety": return "Rolige 90"
        case "Four-Day Flow": return "Fire dager på rad"
        case "Five Sessions": return "Fem økter"
        case "Gentle Ten": return "Ti rolige kilometer"
        case "Time Challenge": return "Tidsutfordringen"
        case "Distance 40": return "40 km på en uke"
        case "Two to Start": return "To økter er nok"
        case "Community 25": return "Fellesskapets 25 km"
        case "Five-Day Streak": return "Fem dager på rad"
        case "One Hour": return "En time i bevegelse"
        case "Active 150": return "150 aktive minutter"
        case "Community Session Cup": return "Fellesskapets øktcup"
        case "Short and Sweet": return "Kort og godt"
        case "Steady 20": return "Jevne 20 km"
        case "Community Time Cup": return "Fellesskapets tidscup"
        case "Two-Day Spark": return "To dager på rad"
        case "Four Session Challenge": return "Fire økter på en uke"
        case "Three to Thrive": return "Tre gode økter"
        case "Two Active Hours": return "To aktive timer"
        case "30K Challenge": return "30 km-utfordringen"
        default: return title
        }
    }

    static func subtitle(_ subtitle: String) -> String {
        switch subtitle {
        case "Run or walk 10 km at your own pace.":
            return ATHLTHLocalization.choose(english: "Run or walk 10 km at your own pace.", norwegian: "Gå eller løp 10 km i ditt eget tempo.")
        case "Complete four runs or walks, with rest as needed.":
            return ATHLTHLocalization.choose(english: "Complete four runs or walks, with rest as needed.", norwegian: "Fullfør fire løpe- eller gåøkter, med hvile etter behov.")
        case "Build up four hours of running or walking over the week.":
            return ATHLTHLocalization.choose(english: "Build up four hours of running or walking over the week.", norwegian: "Samle fire timer med løping eller gåing i løpet av uken.")
        case "Run or walk on three consecutive days.":
            return ATHLTHLocalization.choose(english: "Run or walk on three consecutive days.", norwegian: "Gå eller løp tre dager på rad.")
        case "Collect 21 km over several runs or walks, not one continuous effort.":
            return ATHLTHLocalization.choose(english: "Collect 21 km over several runs or walks, not one continuous effort.", norwegian: "Samle 21 km fordelt på flere løpe- eller gåøkter.")
        case "Aim for 35 km across the week and compare progress on the leaderboard.":
            return ATHLTHLocalization.choose(english: "Aim for 35 km across the week and compare progress on the leaderboard.", norwegian: "Sikt mot 35 km fordelt på uken, og sammenlign fremgangen på ledertavlen.")
        case "Collect 90 minutes of easy running or walking.":
            return ATHLTHLocalization.choose(english: "Collect 90 minutes of easy running or walking.", norwegian: "Samle 90 minutter med rolig løping eller gåing.")
        case "Record a run or walk on four consecutive days.":
            return ATHLTHLocalization.choose(english: "Record a run or walk on four consecutive days.", norwegian: "Registrer en løpe- eller gåøkt fire dager på rad.")
        case "Complete five runs or walks; easy sessions count too.":
            return ATHLTHLocalization.choose(english: "Complete five runs or walks; easy sessions count too.", norwegian: "Fullfør fem løpe- eller gåøkter – rolige økter teller også.")
        case "Spread 10 km of running or walking across the week.":
            return ATHLTHLocalization.choose(english: "Spread 10 km of running or walking across the week.", norwegian: "Fordel 10 km med løping eller gåing utover uken.")
        case "Collect three hours of running or walking this week.":
            return ATHLTHLocalization.choose(english: "Collect three hours of running or walking this week.", norwegian: "Samle tre timer med løping eller gåing denne uken.")
        case "An optional stretch goal for experienced athletes: 40 km across the week.":
            return ATHLTHLocalization.choose(english: "An optional stretch goal for experienced athletes: 40 km across the week.", norwegian: "Et krevende mål for erfarne utøvere: 40 km fordelt på uken.")
        case "Make time for two runs or walks.":
            return ATHLTHLocalization.choose(english: "Make time for two runs or walks.", norwegian: "Finn tid til to løpe- eller gåøkter.")
        case "Run or walk 25 km and follow the shared leaderboard.":
            return ATHLTHLocalization.choose(english: "Run or walk 25 km and follow the shared leaderboard.", norwegian: "Gå eller løp 25 km, og følg den felles ledertavlen.")
        case "Build a five-day streak with easy runs or walks.":
            return ATHLTHLocalization.choose(english: "Build a five-day streak with easy runs or walks.", norwegian: "Bygg en aktivitetsrekke på fem dager med rolige løpe- eller gåøkter.")
        case "Collect one hour of running or walking at your own pace.":
            return ATHLTHLocalization.choose(english: "Collect one hour of running or walking at your own pace.", norwegian: "Samle én time med løping eller gåing i ditt eget tempo.")
        case "Collect 150 minutes of running or walking.":
            return ATHLTHLocalization.choose(english: "Collect 150 minutes of running or walking.", norwegian: "Samle 150 minutter med løping eller gåing.")
        case "Aim for six runs or walks across the week; keep easy days easy.":
            return ATHLTHLocalization.choose(english: "Aim for six runs or walks across the week; keep easy days easy.", norwegian: "Sikt mot seks løpe- eller gåøkter fordelt på uken; hold rolige dager rolige.")
        case "Collect eight kilometres through any mix of running and walking.":
            return ATHLTHLocalization.choose(english: "Collect eight kilometres through any mix of running and walking.", norwegian: "Samle åtte kilometer med valgfri kombinasjon av løping og gåing.")
        case "Collect 20 km across the week without a pace requirement.":
            return ATHLTHLocalization.choose(english: "Collect 20 km across the week without a pace requirement.", norwegian: "Samle 20 km fordelt på uken, uten krav til tempo.")
        case "Aim for five hours of running or walking; compare progress on the leaderboard.":
            return ATHLTHLocalization.choose(english: "Aim for five hours of running or walking; compare progress on the leaderboard.", norwegian: "Sikt mot fem timer med løping eller gåing, og sammenlign fremgangen på ledertavlen.")
        case "Run or walk on two consecutive days.":
            return ATHLTHLocalization.choose(english: "Run or walk on two consecutive days.", norwegian: "Gå eller løp to dager på rad.")
        case "Complete four runs or walks at your own pace.":
            return ATHLTHLocalization.choose(english: "Complete four runs or walks at your own pace.", norwegian: "Fullfør fire løpe- eller gåøkter i ditt eget tempo.")
        case "Complete three runs or walks, with rest between sessions as needed.":
            return ATHLTHLocalization.choose(english: "Complete three runs or walks, with rest between sessions as needed.", norwegian: "Fullfør tre løpe- eller gåøkter, med hvile mellom øktene etter behov.")
        case "Collect two hours of running or walking.":
            return ATHLTHLocalization.choose(english: "Collect two hours of running or walking.", norwegian: "Samle to timer med løping eller gåing.")
        case "Build up 30 km across the week, with easy days and rest as needed.":
            return ATHLTHLocalization.choose(english: "Build up 30 km across the week, with easy days and rest as needed.", norwegian: "Bygg opp 30 km fordelt på uken, med rolige dager og hvile etter behov.")
        case "Start the year with 10 km of running or walking.":
            return ATHLTHLocalization.choose(english: "Start the year with 10 km of running or walking.", norwegian: "Start året med 10 km løping eller gåing.")
        case "Collect two hours of movement at your own pace this Valentine week.":
            return ATHLTHLocalization.choose(english: "Collect two hours of movement at your own pace this Valentine week.", norwegian: "Samle to timer med løping eller gåing i valentinsuken.")
        case "Celebrate Norway with 17 km of running or walking across the week.":
            return ATHLTHLocalization.choose(english: "Celebrate Norway with 17 km of running or walking across the week.", norwegian: "Feir nasjonaldagen med 17 km løping eller gåing fordelt på uken.")
        case "Complete three runs or walks during Halloween week, in daylight or darkness.":
            return ATHLTHLocalization.choose(english: "Complete three runs or walks during Halloween week, in daylight or darkness.", norwegian: "Fullfør tre løpe- eller gåøkter i Halloween-uken, i dagslys eller mørke.")
        case "Enjoy 90 minutes of running or walking during Christmas week.":
            return ATHLTHLocalization.choose(english: "Enjoy 90 minutes of running or walking during Christmas week.", norwegian: "Nyt 90 minutter med løping eller gåing i juleuken.")
        case "Finish the year with 30 km across several runs or walks.":
            return ATHLTHLocalization.choose(english: "Finish the year with 30 km across several runs or walks.", norwegian: "Avslutt året med 30 km fordelt på flere løpe- eller gåøkter.")
        case "Build your week one kilometre at a time.":
            return ATHLTHLocalization.choose(english: "Build your week one kilometre at a time.", norwegian: "Gå eller løp ukens distansemål i ditt eget tempo.")
        case "Complete four run or walk sessions this week.":
            return ATHLTHLocalization.choose(english: "Complete four run or walk sessions this week.", norwegian: "Fullfør fire løpe- eller gåøkter denne uken.")
        case "Move on five different days and keep the rhythm alive.":
            return ATHLTHLocalization.choose(english: "Run or walk on five consecutive days this week.", norwegian: "Gå eller løp fem dager på rad denne uken.")
        case "Stack steady kilometres across the whole week.":
            return ATHLTHLocalization.choose(english: "Stack steady kilometres across the whole week.", norwegian: "Fordel kilometerne utover uken med løping eller gåing.")
        case "Add up 150 minutes at your own pace.":
            return ATHLTHLocalization.choose(english: "Add up 150 minutes at your own pace.", norwegian: "Samle 150 minutter med løping eller gåing i ditt eget tempo.")
        case "Four sessions. Any mix of running and walking.":
            return ATHLTHLocalization.choose(english: "Four sessions. Any mix of running and walking.", norwegian: "Fire økter med valgfri kombinasjon av løping og gåing.")
        case "Reach 30 kilometres before the week is done.":
            return ATHLTHLocalization.choose(english: "Reach 30 kilometres before the week is done.", norwegian: "Gå eller løp 30 kilometer før uken er over.")
        case "Build momentum with activity on four different days.":
            return ATHLTHLocalization.choose(english: "Run or walk on four consecutive days this week.", norwegian: "Gå eller løp fire dager på rad denne uken.")
        case "Collect four hours of run or walk time this week.":
            return ATHLTHLocalization.choose(english: "Collect four hours of run or walk time this week.", norwegian: "Samle fire timer med løping eller gåing denne uken.")
        case "Build a balanced week and finish with 28 kilometres.":
            return ATHLTHLocalization.choose(english: "Build a balanced week and finish with 28 kilometres.", norwegian: "Gå eller løp 28 kilometer fordelt utover uken.")
        case "Complete five qualifying sessions this week.":
            return ATHLTHLocalization.choose(english: "Complete five qualifying sessions this week.", norwegian: "Fullfør fem løpe- eller gåøkter denne uken.")
        case "Work toward 40 kilometres across seven days.":
            return ATHLTHLocalization.choose(english: "Work toward 40 kilometres across seven days.", norwegian: "Gå eller løp 40 kilometer fordelt på sju dager.")
        case "Reach 210 minutes of running or walking.":
            return ATHLTHLocalization.choose(english: "Reach 210 minutes of running or walking.", norwegian: "Samle 210 minutter med løping eller gåing.")
        case "Move on five days and keep your weekly spark going.":
            return ATHLTHLocalization.choose(english: "Run or walk on five consecutive days this week.", norwegian: "Gå eller løp fem dager på rad denne uken.")
        case "Join the community and collect 32 kilometres this week.":
            return ATHLTHLocalization.choose(english: "Join the community and collect 32 kilometres this week.", norwegian: "Gå eller løp 32 km denne uken.")
        case "Start the year strong with a fresh week of movement.":
            return ATHLTHLocalization.choose(english: "Start the year strong with a fresh week of movement.", norwegian: "Start året med løping eller gåing i ditt eget tempo.")
        case "Collect a week of heart-healthy kilometres.":
            return ATHLTHLocalization.choose(english: "Collect a week of heart-healthy kilometres.", norwegian: "Samle kilometer med løping eller gåing denne uken.")
        case "Celebrate Norway with a festive week of movement.":
            return ATHLTHLocalization.choose(english: "Celebrate Norway with a festive week of movement.", norwegian: "Feir nasjonaldagen med en aktiv uke.")
        case "A spooky week of running and walking before the final bell.":
            return ATHLTHLocalization.choose(english: "A spooky week of running and walking before the final bell.", norwegian: "Gå eller løp i ditt eget tempo gjennom Halloween-uken.")
        case "Move through Christmas week at your own pace.":
            return ATHLTHLocalization.choose(english: "Move through Christmas week at your own pace.", norwegian: "Gå eller løp gjennom juleuken i ditt eget tempo.")
        case "Close the year with one final push.":
            return ATHLTHLocalization.choose(english: "Close the year with one final push.", norwegian: "Avslutt året med kilometer fra løping eller gåing.")
        case "Keep moving through the coldest week.":
            return ATHLTHLocalization.choose(english: "Keep moving through the coldest week.", norwegian: "Hold deg i bevegelse gjennom den kaldeste uken.")
        case "Find your kilometres across the Easter week.":
            return ATHLTHLocalization.choose(english: "Find your kilometres across the Easter week.", norwegian: "Finn kilometerne dine i påskeuken.")
        case "A fresh-air challenge for brighter days.":
            return ATHLTHLocalization.choose(english: "A fresh-air challenge for brighter days.", norwegian: "En utfordring i frisk luft for lysere dager.")
        case "Make the most of the long Nordic summer days.":
            return ATHLTHLocalization.choose(english: "Make the most of the long Nordic summer days.", norwegian: "Bruk de lange, lyse sommerdagene.")
        case "Build consistency through a bright summer week.":
            return ATHLTHLocalization.choose(english: "Build consistency through a bright summer week.", norwegian: "Hold jevn aktivitet gjennom en sommeruke.")
        case "Reset your rhythm after summer.":
            return ATHLTHLocalization.choose(english: "Reset your rhythm after summer.", norwegian: "Finn tilbake til rytmen etter sommeren.")
        case "Collect 40 km as the season changes.":
            return ATHLTHLocalization.choose(english: "Collect 40 km as the season changes.", norwegian: "Samle 40 km mens årstiden skifter.")
        case "A spooky week of running before the final bell.":
            return ATHLTHLocalization.choose(english: "A spooky week of running before the final bell.", norwegian: "En skummel uke med løping.")
        case "Skip the queue. Collect kilometres instead.":
            return ATHLTHLocalization.choose(english: "Skip the queue. Collect kilometres instead.", norwegian: "Dropp køen. Samle kilometer i stedet.")
        case "Keep the routine alive through a busy December week.":
            return ATHLTHLocalization.choose(english: "Keep the routine alive through a busy December week.", norwegian: "Hold rutinen i gang i en travel desemberuke.")
        case "Fresh air and easy kilometres between Christmas and New Year.":
            return ATHLTHLocalization.choose(english: "Fresh air and easy kilometres between Christmas and New Year.", norwegian: "Frisk luft og rolige kilometer i romjulen.")
        default: return subtitle
        }
    }
}

struct OfficialWeeklyChallengeArtwork: View {
    let challenge: OfficialWeeklyChallenge
    var preserveOriginalColors = false

    private var recipe: OfficialWeeklyCoverRecipe? {
        OfficialWeeklyCoverRecipe(asset: challenge.heroAsset)
    }

    private var legacyGenericAssets: Set<String> {
        [
            "CommunityHero",
            "TrainHero",
            "HomeHero",
            "ProfileHero"
        ]
    }

    var body: some View {
        Group {
            if let recipe {
                if preserveOriginalColors {
                    originalArtwork(
                        variant: recipe.variant
                    )
                } else {
                    generatedArtwork(recipe)
                }
            } else if let remoteURL = URL(string: challenge.heroAsset),
                      remoteURL.scheme == "https" ||
                      remoteURL.scheme == "http" {
                ATHLTHStorageImage(url: remoteURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    default:
                        fallbackArtwork
                    }
                }
            } else if !legacyGenericAssets.contains(
                        challenge.heroAsset
                      ),
                      !challenge.heroAsset.isEmpty,
                      UIImage(named: challenge.heroAsset) != nil {
                Image(challenge.heroAsset)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                if preserveOriginalColors {
                    originalArtwork(variant: 1)
                } else {
                    fallbackArtwork
                }
            }
        }
    }

    private func originalArtwork(
        variant: Int
    ) -> some View {
        GeometryReader { proxy in
            Image(
                semanticBaseImageName(
                    variant: variant
                )
            )
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .scaledToFill()
            .frame(
                width: proxy.size.width,
                height: proxy.size.height
            )
            .clipped()
        }
    }

    private func generatedArtwork(
        _ recipe: OfficialWeeklyCoverRecipe
    ) -> some View {
        GeometryReader { proxy in
            let size = proxy.size

            ZStack {
                // Keep covers visually tied to what the challenge actually
                // asks the athlete to do. The AI recipe art-directs the
                // treatment, while a local run/walk photo provides the
                // semantic base. This is fast, cached with the app and avoids
                // generating or downloading large images at runtime.
                Image(
                    semanticBaseImageName(
                        variant: recipe.variant
                    )
                )
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .scaledToFill()
                .frame(
                    width: size.width,
                    height: size.height
                )
                .clipped()

                LinearGradient(
                    colors:
                        paletteColors(recipe.palette)
                        .map { $0.opacity(0.26) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                lightOverlay(recipe.light)

                sceneLayer(
                    recipe.scene,
                    size: size,
                    variant: recipe.variant
                )
                .opacity(0.62)

                routeLayer(
                    size: size,
                    variant: recipe.variant,
                    energy: recipe.energy
                )

                motifLayer(recipe.motif)
                    .frame(
                        width: min(size.width * 0.30, 124),
                        height: min(size.width * 0.30, 124)
                    )
                    .offset(
                        x: size.width * 0.30,
                        y: size.height * 0.16
                    )
                    .opacity(0.72)

                LinearGradient(
                    colors: [
                        Color.white.opacity(0.06),
                        Color.clear,
                        Color.black.opacity(0.20)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .clipped()
        }
    }

    private func semanticBaseImageName(
        variant: Int
    ) -> String {
        switch challenge.kind {
        case .distance:
            return variant.isMultiple(of: 2)
                ? "ProgressHero"
                : "StrengthPostWorkoutHero"

        case .sessions:
            return "ProgressHero"

        case .minutes:
            return "StrengthPostWorkoutHero"

        case .streak:
            return "ProgressHero"
        }
    }

    @ViewBuilder
    private func sceneLayer(
        _ scene: String,
        size: CGSize,
        variant: Int
    ) -> some View {
        switch scene {
        case "coast":
            VStack {
                Spacer()
                Image(systemName: "water.waves")
                    .font(.system(size: max(size.width * 0.28, 92)))
                    .foregroundStyle(Color.white.opacity(0.20))
                    .offset(x: variant.isMultiple(of: 2) ? 70 : 110)
            }
        case "forest":
            HStack(alignment: .bottom, spacing: -18) {
                ForEach(0..<4, id: \.self) { index in
                    Image(systemName: "tree.fill")
                        .font(
                            .system(
                                size:
                                    58 +
                                    CGFloat((index + variant) % 3) * 18
                            )
                        )
                        .foregroundStyle(
                            Color.white.opacity(
                                0.10 + Double(index) * 0.025
                            )
                        )
                }
            }
            .offset(
                x: size.width * 0.18,
                y: size.height * 0.14
            )
        case "city":
            HStack(alignment: .bottom, spacing: 8) {
                Image(systemName: "building.fill")
                Image(systemName: "building.2.fill")
                Image(systemName: "building.fill")
            }
            .font(.system(size: max(size.width * 0.13, 48)))
            .foregroundStyle(Color.white.opacity(0.15))
            .offset(
                x: size.width * 0.22,
                y: size.height * 0.16
            )
        case "track":
            ZStack {
                RoundedRectangle(cornerRadius: 80)
                    .stroke(
                        Color.white.opacity(0.18),
                        lineWidth: 5
                    )
                    .frame(
                        width: size.width * 0.54,
                        height: size.height * 0.44
                    )

                RoundedRectangle(cornerRadius: 70)
                    .stroke(
                        Color.white.opacity(0.11),
                        lineWidth: 3
                    )
                    .frame(
                        width: size.width * 0.44,
                        height: size.height * 0.32
                    )
            }
            .rotationEffect(.degrees(-10))
            .offset(x: size.width * 0.22)
        case "studio":
            Image(systemName: "figure.run")
                .font(.system(size: max(size.width * 0.24, 88)))
                .foregroundStyle(Color.white.opacity(0.16))
                .offset(
                    x: size.width * 0.25,
                    y: size.height * 0.10
                )
        case "mountain":
            Image(systemName: "mountain.2.fill")
                .font(.system(size: max(size.width * 0.31, 112)))
                .foregroundStyle(Color.white.opacity(0.16))
                .offset(
                    x: size.width * 0.22,
                    y: size.height * 0.15
                )
        default:
            EmptyView()
        }
    }

    private func routeLayer(
        size: CGSize,
        variant: Int,
        energy: String
    ) -> some View {
        Canvas { context, canvasSize in
            var path = Path()

            let startY =
                canvasSize.height *
                (variant.isMultiple(of: 2) ? 0.72 : 0.66)

            path.move(
                to: CGPoint(
                    x: canvasSize.width * 0.43,
                    y: startY
                )
            )

            path.addCurve(
                to: CGPoint(
                    x: canvasSize.width * 1.05,
                    y: canvasSize.height *
                        (variant > 2 ? 0.22 : 0.35)
                ),
                control1: CGPoint(
                    x: canvasSize.width * 0.62,
                    y: canvasSize.height * 0.78
                ),
                control2: CGPoint(
                    x: canvasSize.width * 0.72,
                    y: canvasSize.height * 0.26
                )
            )

            let opacity: Double
            switch energy {
            case "energetic":
                opacity = 0.52
            case "calm":
                opacity = 0.28
            default:
                opacity = 0.40
            }

            context.stroke(
                path,
                with: .color(Color.white.opacity(opacity)),
                style: StrokeStyle(
                    lineWidth: energy == "energetic" ? 4 : 3,
                    lineCap: .round,
                    dash: [10, 12]
                )
            )
        }
        .frame(width: size.width, height: size.height)
    }

    private func motifLayer(_ motif: String) -> some View {
        let symbol: String

        switch motif {
        case "waves":
            symbol = "wave.3.right"
        case "steps":
            symbol = "figure.walk.motion"
        case "pulse":
            symbol = "waveform.path.ecg"
        case "streak":
            symbol = "flame.fill"
        case "group":
            symbol = "person.3.fill"
        default:
            symbol = "figure.run"
        }

        return Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color.white.opacity(0.13))
            .rotationEffect(.degrees(-8))
    }

    private func lightOverlay(_ light: String) -> some View {
        RadialGradient(
            colors: [
                lightColor(light).opacity(0.42),
                lightColor(light).opacity(0.08),
                Color.clear
            ],
            center: .topTrailing,
            startRadius: 10,
            endRadius: 270
        )
    }

    private func paletteColors(_ palette: String) -> [Color] {
        switch palette {
        case "ocean":
            return [
                Color(red: 0.12, green: 0.42, blue: 0.62),
                Color(red: 0.35, green: 0.68, blue: 0.75),
                Color(red: 0.86, green: 0.82, blue: 0.68)
            ]
        case "amber":
            return [
                Color(red: 0.64, green: 0.30, blue: 0.15),
                Color(red: 0.88, green: 0.55, blue: 0.26),
                Color(red: 0.94, green: 0.80, blue: 0.56)
            ]
        case "violet":
            return [
                Color(red: 0.32, green: 0.26, blue: 0.64),
                Color(red: 0.54, green: 0.43, blue: 0.78),
                Color(red: 0.88, green: 0.72, blue: 0.70)
            ]
        case "rose":
            return [
                Color(red: 0.64, green: 0.28, blue: 0.40),
                Color(red: 0.84, green: 0.50, blue: 0.56),
                Color(red: 0.93, green: 0.77, blue: 0.67)
            ]
        case "slate":
            return [
                Color(red: 0.22, green: 0.30, blue: 0.36),
                Color(red: 0.43, green: 0.55, blue: 0.59),
                Color(red: 0.82, green: 0.81, blue: 0.73)
            ]
        default:
            return [
                Color(red: 0.16, green: 0.53, blue: 0.42),
                Color(red: 0.50, green: 0.74, blue: 0.61),
                Color(red: 0.88, green: 0.83, blue: 0.66)
            ]
        }
    }

    private func lightColor(_ light: String) -> Color {
        switch light {
        case "sunrise":
            return Color(red: 1.0, green: 0.71, blue: 0.47)
        case "golden_hour":
            return Color(red: 1.0, green: 0.76, blue: 0.43)
        case "dusk":
            return Color(red: 0.52, green: 0.48, blue: 0.82)
        default:
            return .white
        }
    }

    private var fallbackArtwork: some View {
        GeometryReader { proxy in
            ZStack {
                Image(
                    semanticBaseImageName(
                        variant: 1
                    )
                )
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .scaledToFill()
                .frame(
                    width: proxy.size.width,
                    height: proxy.size.height
                )
                .clipped()

                LinearGradient(
                    colors:
                        fallbackColors
                        .map { $0.opacity(0.22) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                LinearGradient(
                    colors: [
                        Color.clear,
                        Color.black.opacity(0.20)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Image(systemName: challenge.kind.icon)
                    .font(.system(size: 70, weight: .semibold))
                    .foregroundStyle(
                        Color.white.opacity(0.16)
                    )
                    .rotationEffect(.degrees(-8))
                    .offset(
                        x: proxy.size.width * 0.30,
                        y: proxy.size.height * 0.18
                    )
            }
            .clipped()
        }
    }

    private var fallbackColors: [Color] {
        switch challenge.kind {
        case .distance:
            return [
                Color(red: 0.16, green: 0.53, blue: 0.42),
                Color(red: 0.50, green: 0.74, blue: 0.61),
                Color(red: 0.88, green: 0.83, blue: 0.66)
            ]
        case .sessions:
            return [
                Color(red: 0.35, green: 0.30, blue: 0.68),
                Color(red: 0.55, green: 0.43, blue: 0.78),
                Color(red: 0.88, green: 0.72, blue: 0.61)
            ]
        case .minutes:
            return [
                Color(red: 0.16, green: 0.46, blue: 0.69),
                Color(red: 0.43, green: 0.69, blue: 0.80),
                Color(red: 0.88, green: 0.82, blue: 0.67)
            ]
        case .streak:
            return [
                Color(red: 0.70, green: 0.34, blue: 0.18),
                Color(red: 0.88, green: 0.55, blue: 0.28),
                Color(red: 0.92, green: 0.80, blue: 0.59)
            ]
        }
    }
}

/// Community-only presentation of the original official weekly challenge.
/// The existing store, artwork, countdown and details remain authoritative.
struct CommunityWeeklyChallengeHero: View {
    @EnvironmentObject private var store: OfficialWeeklyChallengeStore
    @EnvironmentObject private var health: HealthKitManager
    let challenge: OfficialWeeklyChallenge
    let profiles: [SocialProfileCard]
    var embeddedInTopHero = false

    // Indicative difficulty for the weekly target, not a personal fitness assessment.
    private var difficultyTitle: String {
        let easy: Double
        let demanding: Double
        switch challenge.kind {
        case .distance: (easy, demanding) = (10, 30)
        case .sessions: (easy, demanding) = (3, 5)
        case .minutes: (easy, demanding) = (90, 210)
        case .streak: (easy, demanding) = (3, 5)
        }
        if challenge.targetValue <= easy {
            return ATHLTHLocalization.choose(english: "Accessible", norwegian: "Lavterskel")
        }
        if challenge.targetValue >= demanding {
            return ATHLTHLocalization.choose(english: "Challenging", norwegian: "Krevende")
        }
        return ATHLTHLocalization.choose(english: "Moderate", norwegian: "Middels")
    }

    @ViewBuilder
    private var challengeBadge: some View {
        Label(ATHLTHLocalization.choose(english: "WEEKLY CHALLENGE", norwegian: "UKENS CHALLENGE"), systemImage: "trophy.fill")
            .font(.caption2.bold()).tracking(0.7)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(ATHLTHTrainDesign.paleGold, in: Capsule())
        Text(difficultyTitle)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.94))
    }

    var body: some View {
        NavigationLink {
            OfficialWeeklyChallengeDetailView(challengeID: challenge.id)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { challengeBadge }
                    VStack(alignment: .leading, spacing: 6) { challengeBadge }
                }
                Text(OfficialWeeklyNorwegianCopy.title(challenge.title))
                    .font(.system(.title, design: .serif).weight(.semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(OfficialWeeklyNorwegianCopy.subtitle(challenge.subtitle))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if challenge.isActive {
                    let value = max(store.completionValue(for: challenge.id) ?? 0,
                                    OfficialWeeklyChallengeProgress.currentValue(challenge: challenge, workouts: health.workouts))
                    let fraction = challenge.targetValue > 0 ? min(max(value / challenge.targetValue, 0), 1) : 0
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(ATHLTHLocalization.choose(english: "Your progress", norwegian: "Din fremgang"))
                            Spacer()
                            Text(fraction >= 1
                                 ? ATHLTHLocalization.choose(english: "Goal reached", norwegian: "Mål nådd")
                                 : min(fraction, 0.99).formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        ProgressView(value: fraction)
                            .tint(ATHLTHTrainDesign.gold)
                        Text(ATHLTHLocalization.choose(english: "Target: ", norwegian: "Mål: ") + challenge.kind.targetText(challenge.targetValue))
                            .font(.caption2)
                            .foregroundStyle(.white)
                    }
                } else {
                    Text(ATHLTHLocalization.choose(english: "Target: ", norwegian: "Mål: ") + challenge.kind.targetText(challenge.targetValue))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                }
                if embeddedInTopHero {
                    let ids = Set(store.participantIDs(for: challenge.id))
                    let friends = profiles.filter { ids.contains($0.userID) }
                    if !friends.isEmpty {
                        let names = friends.prefix(3).map(\.resolvedName).joined(separator: ", ")
                        let more = friends.count > 3 ? " +\(friends.count - 3)" : ""
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(english: "Friends participating", norwegian: "Venner som deltar"))
                                .font(.caption.weight(.medium))
                            Text(names + more).font(.subheadline.bold()).lineLimit(2)
                            if challenge.isActive,
                               let standing = store.friendStanding(for: challenge.id, friends: Set(friends.map(\.userID))) {
                                Label(ATHLTHLocalization.choose(english: "Rank \(standing.rank) of \(standing.total) among friends",
                                                               norwegian: "\(standing.rank). plass av \(standing.total) i vennegjengen"),
                                      systemImage: "medal")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 2)
                HStack(spacing: 8) {
                    participantAvatars
                    VStack(alignment: .leading, spacing: 3) {
                        Label("\(store.participantCount(for: challenge.id).formatted()) " +
                              ATHLTHLocalization.choose(english: "participants", norwegian: "deltar"), systemImage: "person.2.fill")
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Label(challenge.startsAt > context.date
                                ? ATHLTHLocalization.choose(english: "Starts ", norwegian: "Starter ") + challenge.startsAt.formatted(.dateTime.month(.abbreviated).day())
                                : OfficialWeeklyChallengeCountdown.remaining(until: challenge.endsAt, now: context.date),
                                  systemImage: "clock")
                        }
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 38, height: 38)
                        .background(.white, in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .padding(embeddedInTopHero ? 4 : 14)
            .padding(.bottom, embeddedInTopHero ? 10 : 0)
            .frame(maxWidth: .infinity, minHeight: embeddedInTopHero ? 190 : 168, alignment: .leading)
            .background {
                if !embeddedInTopHero {
                    CommunityWeeklyChallengeHeroBackground(challenge: challenge)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-community-weekly-challenge")
        .task(id: health.workouts.map(\.id)) {
            // Merely browsing Community never enrolls a user.
            guard store.isJoined(challenge.id) else { return }
            await store.syncCompletionState(workouts: health.workouts)
        }
    }

    private var participantAvatars: some View {
        let ids = Set(store.participantIDs(for: challenge.id))
        let visible = profiles.filter { ids.contains($0.userID) }
        let shown = Array(visible.prefix(3))
        let remaining = max(0, store.participantCount(for: challenge.id) - shown.count)
        return HStack(spacing: -7) {
            ForEach(shown, id: \.userID) { profile in
                OfficialChallengeAvatar(url: profile.avatarURL.flatMap(URL.init(string:)),
                                        fallback: profile.resolvedName, size: 28)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
            }
            if remaining > 0 {
                Text("+\(remaining.formatted(.number.notation(.compactName)))")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(Color.black.opacity(0.65), in: Capsule())
            }
        }
        .accessibilityHidden(true)
    }
}

/// A shared photo treatment so Community can extend the weekly artwork
/// behind its header without rendering a second copy of the image.
struct CommunityWeeklyChallengeHeroBackground: View {
    let challenge: OfficialWeeklyChallenge

    var body: some View {
        GeometryReader { geometry in
            OfficialWeeklyChallengeArtwork(challenge: challenge, preserveOriginalColors: true)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
        .overlay {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.86), location: 0),
                .init(color: .black.opacity(0.58), location: 0.53),
                .init(color: .black.opacity(0.13), location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        }
        .overlay {
            LinearGradient(colors: [.black.opacity(0.40), .clear, .black.opacity(0.42)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}


struct OfficialWeeklyChallengeCard: View {
    @EnvironmentObject private var store: OfficialWeeklyChallengeStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var social: SocialStore

    let challenge: OfficialWeeklyChallenge
    let profiles: [SocialProfileCard]
    var automaticallyJoin: Bool = true

    @State private var showingDetails = false

    private var joined: Bool {
        store.isJoined(challenge.id)
    }

    private var progress: Double {
        guard joined || automaticallyJoin else { return 0 }
        let localValue =
            OfficialWeeklyChallengeProgress.currentValue(
                challenge: challenge,
                workouts: health.workouts
            )
        let storedValue =
            store.completionValue(for: challenge.id) ?? 0

        return min(
            max(localValue, storedValue) /
                max(challenge.targetValue, 0.0001),
            1
        )
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            challengeArtwork

            ZStack {
                LinearGradient(
                    stops: [
                        .init(
                            color: Color.white.opacity(0.94),
                            location: 0
                        ),
                        .init(
                            color: Color.white.opacity(0.70),
                            location: 0.36
                        ),
                        .init(
                            color: Color.white.opacity(0.18),
                            location: 0.64
                        ),
                        .init(
                            color: Color.clear,
                            location: 1
                        )
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                LinearGradient(
                    stops: [
                        .init(
                            color: Color.clear,
                            location: 0.46
                        ),
                        .init(
                            color: Color.black.opacity(0.10),
                            location: 0.70
                        ),
                        .init(
                            color: Color.black.opacity(0.54),
                            location: 1
                        )
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label(
                        ATHLTHLocalization.choose(english: "WEEKLY CHALLENGE", norwegian: "UKENS UTFORDRING"),
                        systemImage: "trophy.fill"
                    )
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(ATHLTHPlanDesign.accent)
                    .padding(.horizontal, 11)
                    .frame(height: 29)
                    .background(
                        ATHLTHTheme.champagneSoft.opacity(0.96),
                        in: Capsule()
                    )

                    Spacer()

                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(
                            challenge.startsAt > context.date
                                ? ATHLTHLocalization.choose(
                                    english: "Starts " + challenge.startsAt.formatted(.dateTime.month(.abbreviated).day()),
                                    norwegian: "Starter " + challenge.startsAt.formatted(.dateTime.month(.abbreviated).day())
                                )
                                : OfficialWeeklyChallengeCountdown.remaining(
                                    until: challenge.endsAt,
                                    now: context.date
                                )
                        )
                    }
                    .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            ATHLTHTheme.primaryText.opacity(0.78)
                        )
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            Color.white.opacity(0.78),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .stroke(
                                    Color.white.opacity(0.90),
                                    lineWidth: 0.7
                                )
                        }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(OfficialWeeklyNorwegianCopy.title(challenge.title))
                        .font(.system(size: 24, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)

                    Text(OfficialWeeklyNorwegianCopy.subtitle(challenge.subtitle))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.primaryText.opacity(0.70))
                        .lineLimit(2)
                }
                .frame(maxWidth: 245, alignment: .leading)

                Spacer(minLength: 12)

                HStack(alignment: .bottom, spacing: 12) {
                    Label("\(store.participantCount(for: challenge.id).formatted()) " +
                          ATHLTHLocalization.choose(english: "participants", norwegian: "deltakere"),
                          systemImage: "person.2.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.38), in: Capsule())
                    Spacer(minLength: 8)

                    NavigationLink {
                        OfficialWeeklyChallengeDetailView(challengeID: challenge.id)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .frame(width: 42, height: 42)
                            .background(.white.opacity(0.88), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)

            VStack {
                Spacer()

                HStack {
                    Spacer()

                    if joined || automaticallyJoin {
                        progressRing
                            .padding(.trailing, 16)
                            .padding(.bottom, 48)
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .frame(height: 168)
        .frame(maxWidth: .infinity)
        .clipShape(
            RoundedRectangle(
                cornerRadius: ATHLTHPlanDesign.cardRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: ATHLTHPlanDesign.cardRadius,
                style: .continuous
            )
            .stroke(ATHLTHPlanDesign.outline, lineWidth: 0.8)
        }
        .shadow(
            color: ATHLTHTheme.accentDeep.opacity(0.045),
            radius: 9,
            y: 4
        )
        .contentShape(
            RoundedRectangle(
                cornerRadius: ATHLTHPlanDesign.cardRadius,
                style: .continuous
            )
        )
        .onTapGesture {
            showingDetails = true
        }
        .navigationDestination(isPresented: $showingDetails) {
            OfficialWeeklyChallengeDetailView(
                challengeID: challenge.id
            )
        }
        .task(id: health.workouts.map(\.id)) {
            if automaticallyJoin { await store.ensureParticipation(for: challenge) }
            guard store.isJoined(challenge.id) else { return }
            await store.syncCompletionState(
                workouts: health.workouts
            )
        }
    }

    private var challengeArtwork: some View {
        OfficialWeeklyChallengeArtwork(
            challenge: challenge
        )
    }

    private var visibleParticipantProfiles: [SocialProfileCard] {
        let ids = Set(store.participantIDs(for: challenge.id))
        return profiles.filter { ids.contains($0.userID) }
    }

    private var friendParticipantCount: Int {
        store.participantIDs(for: challenge.id)
            .filter { social.isMutualFollow($0) }
            .count
    }

    private var progressRing: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.56))

            Circle()
                .stroke(Color.white.opacity(0.22), lineWidth: 7)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    Color.white,
                    style: StrokeStyle(
                        lineWidth: 7,
                        lineCap: .round
                    )
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: 0) {
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text(ATHLTHLocalization.choose(english: "complete", norwegian: "fullført"))
                    .font(.system(size: 8, weight: .medium))
            }
            .foregroundStyle(.white)
        }
        .frame(width: 76, height: 76)
    }

}

private struct OfficialWeeklyFriendProgressRow: Identifiable {
    var id: UUID { profile.userID }

    let profile: SocialProfileCard
    let value: Double
}

struct OfficialWeeklyChallengeDetailView: View {
    @EnvironmentObject private var store: OfficialWeeklyChallengeStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var social: SocialStore

    let challengeID: UUID

    private enum DetailPage: String, Identifiable {
        case leaderboard, information
        var id: String { rawValue }
    }
    @State private var detailPage: DetailPage?

    private var challenge: OfficialWeeklyChallenge? {
        store.challenges.first { $0.id == challengeID }
    }

    private var countedWorkouts: [WorkoutSummary] {
        guard let challenge else { return [] }

        return OfficialWeeklyChallengeProgress.countedWorkouts(
            challenge: challenge,
            workouts: health.workouts
        )
    }

    var body: some View {
        Group {
            if let challenge {
                ScrollView {
                    challengeDetailCard(challenge)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 32)
                }
                .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Weekly Challenge",
                    norwegian: "Ukens utfordring"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .sheet(item: $detailPage) { page in
                    challengeDetails(page)
                }
                .task(id: health.workouts.map(\.id)) {
                    await store.ensureParticipation(for: challenge)
                    await store.syncCompletionState(workouts: health.workouts)
                }
            } else {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(english: "Challenge unavailable", norwegian: "Utfordringen er utilgjengelig"),
                    systemImage: "trophy",
                    description: Text(
                        "This challenge is no longer available."
                    )
                )
            }
        }
    }

    private func challengeDetails(_ page: DetailPage) -> some View {
        NavigationStack {
            ScrollView {
                if let challenge {
                    LazyVStack(spacing: 16) {
                        switch page {
                        case .leaderboard:
                            leaderboardSection(challenge)
                            friendsProgressSection(challenge)
                        case .information:
                            rulesSection(challenge)
                            countedWorkoutsSection
                        }
                    }
                    .padding(16)
                }
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(page == .leaderboard
                ? ATHLTHLocalization.choose(english: "Leaderboard", norwegian: "Ledertavle")
                : ATHLTHLocalization.choose(english: "How it works", norwegian: "Slik fungerer det"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                        detailPage = nil
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - Weekly challenge detail card

    private func challengeDetailCard(
        _ challenge: OfficialWeeklyChallenge
    ) -> some View {
        let value = resolvedCurrentValue(for: challenge)
        let fraction = min(max(value / max(challenge.targetValue, 0.0001), 0), 1)
        let percent = "\(Int((fraction * 100).rounded()))%"

        return VStack(alignment: .leading, spacing: 22) {
            detailArtwork(challenge)
            detailIdentity(challenge)
            Divider()
                .overlay(ATHLTHTheme.accentDeep.opacity(0.06))
            detailProgress(challenge, value: value, fraction: fraction, percent: percent)
            detailActions
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(ATHLTHPlanDesign.canvas)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(ATHLTHTheme.champagneSoft.opacity(0.20))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(ATHLTHTheme.accentDeep.opacity(0.13), lineWidth: 0.8)
        }
        .shadow(color: ATHLTHTheme.accentDeep.opacity(0.07), radius: 18, x: 0, y: 8)
    }

    private func detailArtwork(
        _ challenge: OfficialWeeklyChallenge
    ) -> some View {
        Color.clear
            .frame(height: 148)
            .overlay {
                OfficialWeeklyChallengeArtwork(
                    challenge: challenge,
                    preserveOriginalColors: true
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityHidden(true)
    }

    private func detailIdentity(
        _ challenge: OfficialWeeklyChallenge
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Label(dateRangeText(for: challenge), systemImage: "calendar")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)

                Spacer(minLength: 4)

                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Label(
                        challenge.startsAt > context.date
                            ? ATHLTHLocalization.choose(english: "Upcoming", norwegian: "Kommende")
                            : OfficialWeeklyChallengeCountdown.remaining(until: challenge.endsAt, now: context.date),
                        systemImage: "clock"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(ATHLTHTheme.accent.opacity(0.12), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(OfficialWeeklyNorwegianCopy.title(challenge.title))
                    .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                Text(OfficialWeeklyNorwegianCopy.subtitle(challenge.subtitle))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func detailProgress(
        _ challenge: OfficialWeeklyChallenge,
        value: Double,
        fraction: Double,
        percent: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Label(
                    ATHLTHLocalization.choose(english: "Your progress", norwegian: "Din fremdrift"),
                    systemImage: challenge.kind.icon
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)

                Spacer(minLength: 6)

                Text(percent)
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .accessibilityHidden(true)
            }

            Text(resolvedProgressText(for: challenge, value: value))
                .font(.system(.title, design: .serif).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .tint(ATHLTHTheme.accentDeep)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Challenge completed", norwegian: "Utfordring fullført"))
                .accessibilityValue(percent)

            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(english: "Weekly target", norwegian: "Ukens mål"))
                    .foregroundStyle(ATHLTHTheme.mutedText)

                Spacer(minLength: 8)

                Text(fraction >= 1
                    ? ATHLTHLocalization.choose(english: "Target reached", norwegian: "Målet er nådd")
                    : ATHLTHLocalization.choose(english: "Keep going", norwegian: "På vei mot målet"))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
            .font(.caption.weight(.medium))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ATHLTHTheme.accent.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }

    private var detailActions: some View {
        VStack(spacing: 8) {
            Button {
                detailPage = .leaderboard
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "trophy")
                        .font(.system(size: 19, weight: .medium))
                    Text(ATHLTHLocalization.choose(english: "View leaderboard", norwegian: "Se ledertavle"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 17)
                .padding(.vertical, 15)
                .frame(minHeight: 54)
                .background(
                    ATHLTHTrainDesign.bronze,
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-weekly-leaderboard")

            Button {
                detailPage = .information
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 18, weight: .medium))
                    Text(ATHLTHLocalization.choose(english: "How it works", norwegian: "Slik fungerer det"))
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .padding(.horizontal, 17)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-weekly-information")
        }
    }

    private func friendsProgressSection(
        _ challenge: OfficialWeeklyChallenge
    ) -> some View {
        let rows = friendProgressRows(for: challenge)

        return Group {
            if !rows.isEmpty {
                ATHLTHPlanSurface {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(english: "Friends in this challenge", norwegian: "Venner i utfordringen"))
                                .font(.title3.bold())

                            Text(
                                ATHLTHLocalization.choose(english: "See how your mutual follows are progressing.", norwegian: "Se hvordan vennene dine ligger an.")
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text("\(rows.count)")
                            .font(.title3.bold())
                            .monospacedDigit()
                            .foregroundStyle(
                                ATHLTHTheme.accentDeep
                            )
                    }

                    VStack(spacing: 0) {
                        ForEach(rows) { row in
                            HStack(spacing: 12) {
                                OfficialChallengeAvatar(
                                    url:
                                        row.profile.avatarURL
                                            .flatMap(
                                                URL.init(string:)
                                            ),
                                    fallback:
                                        row.profile.resolvedName,
                                    size: 40
                                )

                                VStack(
                                    alignment: .leading,
                                    spacing: 4
                                ) {
                                    HStack {
                                        Text(
                                            row.profile.resolvedName
                                        )
                                        .font(
                                            .subheadline
                                                .weight(.semibold)
                                        )
                                        .lineLimit(1)

                                        Spacer()

                                        Text(
                                            challenge.kind.targetText(
                                                row.value
                                            )
                                        )
                                        .font(
                                            .caption
                                                .monospacedDigit()
                                                .weight(.bold)
                                        )
                                    }

                                    ProgressView(
                                        value: min(
                                            max(
                                                row.value /
                                                max(
                                                    challenge.targetValue,
                                                    0.0001
                                                ),
                                                0
                                            ),
                                            1
                                        )
                                    )
                                    .tint(
                                        ATHLTHTheme.accentDeep
                                    )

                                    Text(
                                        friendDifferenceText(
                                            row.value,
                                            challenge: challenge
                                        )
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 10)

                            if row.id != rows.last?.id {
                                Divider()
                                    .padding(.leading, 52)
                            }
                        }
                    }
                }
            }
        }
    }

    private func friendProgressRows(
        for challenge: OfficialWeeklyChallenge
    ) -> [OfficialWeeklyFriendProgressRow] {
        store.participants
            .filter {
                $0.challengeID == challenge.id &&
                social.isMutualFollow($0.userID)
            }
            .compactMap { participant in
                guard let profile =
                        social.profile(for: participant.userID)
                else {
                    return nil
                }

                return OfficialWeeklyFriendProgressRow(
                    profile: profile,
                    value: participant.completionValue ?? 0
                )
            }
            .sorted {
                if $0.value == $1.value {
                    return $0.profile.resolvedName
                        .localizedCaseInsensitiveCompare(
                            $1.profile.resolvedName
                        ) == .orderedAscending
                }

                return $0.value > $1.value
            }
    }

    private func friendDifferenceText(
        _ friendValue: Double,
        challenge: OfficialWeeklyChallenge
    ) -> String {
        let delta =
            friendValue -
            resolvedCurrentValue(for: challenge)

        if abs(delta) < 0.0001 {
            return ATHLTHLocalization.choose(english: "Level with you", norwegian: "Likt med deg")
        }

        let amount =
            challenge.kind.targetText(
                abs(delta)
            )

        return delta > 0
            ? ATHLTHLocalization.choose(english: "\(amount) ahead of you", norwegian: "\(amount) foran deg")
            : ATHLTHLocalization.choose(english: "\(amount) behind you", norwegian: "\(amount) bak deg")
    }

    private func leaderboardSection(
        _ challenge: OfficialWeeklyChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Leaderboard")
                        .font(.title3.bold())

                    Text(
                        "Community progress for this weekly challenge."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if let rank = store.rank(for: challenge.id) {
                    Text("#\(rank)")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
            }

            let leaders = store.leadingParticipants(
                for: challenge.id,
                limit: 5
            )

            if leaders.isEmpty {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(english: "No leaderboard yet", norwegian: "Ingen resultatliste ennå"),
                    systemImage: "trophy",
                    description: Text(
                        "Progress appears here as participants complete qualifying workouts."
                    )
                )
                .padding(.vertical, 10)
            } else {
                VStack(spacing: 0) {
                    ForEach(
                        Array(leaders.enumerated()),
                        id: \.element.userID
                    ) { index, participant in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(
                                    index < 3
                                        ? ATHLTHTheme.accentDeep
                                        : .secondary
                                )
                                .frame(width: 24)

                            ZStack {
                                Circle()
                                    .fill(
                                        index == 0
                                            ? ATHLTHTheme.champagneSoft
                                            : ATHLTHTheme.surfaceStone
                                    )

                                Image(
                                    systemName:
                                        index == 0
                                            ? "trophy.fill"
                                            : "figure.run"
                                )
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(
                                    ATHLTHTheme.accentDeep
                                )
                            }
                            .frame(width: 34, height: 34)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    participantLabel(
                                        participant,
                                        rank: index + 1,
                                        challenge: challenge
                                    )
                                )
                                .font(.subheadline.weight(.semibold))

                                Text(
                                    leaderboardProgressText(
                                        participant,
                                        challenge: challenge
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            let fraction = min(
                                max(
                                    (participant.completionValue ?? 0) /
                                    max(challenge.targetValue, 0.0001),
                                    0
                                ),
                                1
                            )

                            Text(
                                "\(Int((fraction * 100).rounded()))%"
                            )
                            .font(.subheadline.bold())
                            .monospacedDigit()
                        }
                        .padding(.vertical, 9)

                        if index < leaders.count - 1 {
                            Divider()
                                .padding(.leading, 70)
                        }
                    }
                }
            }
        }
    }

    private var countedWorkoutsSection: some View {
        ATHLTHPlanSurface {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Counted workouts", norwegian: "Tellende økter"))
                        .font(.title3.bold())

                    Text(
                        "Qualifying activity during the challenge window."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(countedWorkouts.count)")
                    .font(.title3.bold())
                    .monospacedDigit()
            }

            if countedWorkouts.isEmpty {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(english: "No qualifying workouts yet", norwegian: "Ingen gyldige økter ennå"),
                    systemImage: "figure.walk.motion",
                    description: Text(
                        "Complete a qualifying workout and it will appear here after Health syncs."
                    )
                )
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(countedWorkouts) { workout in
                        OfficialWeeklyCountedWorkoutRow(
                            workout: workout
                        )

                        if workout.id != countedWorkouts.last?.id {
                            Divider()
                                .padding(.leading, 46)
                        }
                    }
                }
            }
        }
    }

    private func rulesSection(
        _ challenge: OfficialWeeklyChallenge
    ) -> some View {
        ATHLTHPlanSurface {
            Text("How it works")
                .font(.title3.bold())

            VStack(alignment: .leading, spacing: 13) {
                detailRuleRow(
                    icon: "calendar",
                    title: "Challenge window",
                    detail: dateRangeText(for: challenge)
                )

                detailRuleRow(
                    icon: challenge.kind.icon,
                    title: ATHLTHLocalization.choose(english: "Target", norwegian: "Mål"),
                    detail: challenge.kind.targetText(
                        challenge.targetValue
                    )
                )

                detailRuleRow(
                    icon: "checkmark.shield",
                    title: "What counts",
                    detail: ruleDescription(for: challenge)
                )

                detailRuleRow(
                    icon: "arrow.triangle.2.circlepath",
                    title: "Automatic tracking",
                    detail:
                        ATHLTHLocalization.choose(english: "ATHLTH checks synced workouts and updates your progress automatically while you participate.", norwegian: "ATHLTH sjekker synkroniserte økter og oppdaterer fremgangen automatisk så lenge du er med.")
                )
            }
        }
    }

    private func detailRuleRow(
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 34, height: 34)
                .background(
                    ATHLTHTheme.accent.opacity(0.09),
                    in: RoundedRectangle(
                        cornerRadius: 10,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))

                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    private func resolvedCurrentValue(
        for challenge: OfficialWeeklyChallenge
    ) -> Double {
        let localValue =
            OfficialWeeklyChallengeProgress.currentValue(
                challenge: challenge,
                workouts: health.workouts
            )

        return max(
            localValue,
            store.completionValue(for: challenge.id) ?? 0
        )
    }

    private func resolvedProgressText(
        for challenge: OfficialWeeklyChallenge,
        value: Double
    ) -> String {
        switch challenge.kind {
        case .distance:
            return value.formatted(.number.precision(.fractionLength(1))) + " / " +
                challenge.targetValue.formatted(.number.precision(.fractionLength(0...1))) + " km"
        case .sessions:
            return "\(Int(value.rounded(.down))) / \(Int(challenge.targetValue.rounded())) " +
                ATHLTHLocalization.choose(english: "workouts", norwegian: "økter")
        case .minutes:
            return "\(Int(value.rounded(.down))) / \(Int(challenge.targetValue.rounded())) min"
        case .streak:
            return "\(Int(value.rounded(.down))) / \(Int(challenge.targetValue.rounded())) " +
                ATHLTHLocalization.choose(english: "days", norwegian: "dager")
        }
    }

    private func dateRangeText(
        for challenge: OfficialWeeklyChallenge
    ) -> String {
        let start = challenge.startsAt.formatted(
            .dateTime.month(.abbreviated).day()
        )
        let end = challenge.endsAt.formatted(
            .dateTime.month(.abbreviated).day()
        )

        return "\(start) – \(end)"
    }

    private func participantLabel(
        _ participant: OfficialWeeklyChallengeParticipant,
        rank: Int,
        challenge: OfficialWeeklyChallenge
    ) -> String {
        if let currentRank = store.rank(for: challenge.id),
           currentRank == rank {
            return ATHLTHLocalization.choose(english: "You", norwegian: "Du")
        }

        return "Participant \(rank)"
    }

    private func leaderboardProgressText(
        _ participant: OfficialWeeklyChallengeParticipant,
        challenge: OfficialWeeklyChallenge
    ) -> String {
        let value = participant.completionValue ?? 0

        switch challenge.kind {
        case .distance:
            return String(format: "%.1f km", value)
        case .sessions:
            return ATHLTHLocalization.choose(english: "\(Int(value.rounded(.down))) workouts", norwegian: "\(Int(value.rounded(.down))) økter")
        case .minutes:
            return "\(Int(value.rounded(.down))) min"
        case .streak:
            return ATHLTHLocalization.choose(english: "\(Int(value.rounded(.down))) days", norwegian: "\(Int(value.rounded(.down))) dager")
        }
    }

    private func ruleDescription(
        for challenge: OfficialWeeklyChallenge
    ) -> String {
        switch challenge.kind {
        case .distance:
            return ATHLTHLocalization.choose(english: "Registered running and walking distance inside the challenge window counts toward the target.", norwegian: "Registrert distanse fra løping og gange i perioden teller mot målet.")
        case .sessions:
            return ATHLTHLocalization.choose(english: "Qualifying registered workouts inside the challenge window count toward the session target.", norwegian: "Gyldige registrerte økter i perioden teller mot målet.")
        case .minutes:
            return ATHLTHLocalization.choose(english: "Qualifying workout minutes inside the challenge window count toward the target.", norwegian: "Gyldige treningsminutter i perioden teller mot målet.")
        case .streak:
            return ATHLTHLocalization.choose(
                english: "Record a run or walk on consecutive days within the challenge week.",
                norwegian: "Registrer en løpe- eller gåøkt på sammenhengende dager i utfordringsuken."
            )
        }
    }
}

private struct OfficialWeeklyCountedWorkoutRow: View {
    let workout: WorkoutSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(
                systemName:
                    workout.activity == .walking
                        ? "figure.walk"
                        : "figure.run"
            )
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(
                workout.activity == .walking
                    ? Color.green
                    : ATHLTHTheme.accent
            )
            .frame(width: 34, height: 34)
            .background(
                (
                    workout.activity == .walking
                        ? Color.green
                        : ATHLTHTheme.accent
                )
                .opacity(0.09),
                in: RoundedRectangle(
                    cornerRadius: 10,
                    style: .continuous
                )
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    workout.activity == .walking
                        ? "Walk"
                        : "Run"
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    workout.startDate.formatted(
                        date: .abbreviated,
                        time: .shortened
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                if let distance = workout.distanceMeters,
                   distance > 0 {
                    Text(
                        String(
                            format: "%.2f km",
                            distance / 1_000
                        )
                    )
                    .font(.subheadline.bold())
                }

                Text(durationText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 9)
    }

    private var durationText: String {
        let minutes = max(
            Int((workout.duration / 60).rounded()),
            0
        )

        if minutes >= 60 {
            return "\(minutes / 60)h \(minutes % 60)m"
        }

        return "\(minutes) min"
    }
}

struct OfficialWeeklyChallengeTemplate: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let kind: OfficialRunningChallengeKind
    let targetValue: Double
    let season: String
    let icon: String

    static let seasonal: [Self] = [
        .init(id: "new-year", title: "New Year Kickoff", subtitle: "Start the year strong with a fresh week of movement.", kind: .distance, targetValue: 25, season: "JANUARY", icon: "sparkles"),
        .init(id: "winter", title: "Winter Miles", subtitle: "Keep moving through the coldest week.", kind: .distance, targetValue: 30, season: "WINTER", icon: "snowflake"),
        .init(id: "valentine", title: "Heart Run", subtitle: "Collect a week of heart-healthy kilometres.", kind: .distance, targetValue: 21, season: "VALENTINE", icon: "heart.fill"),
        .init(id: "easter", title: "Easter Hunt", subtitle: "Find your kilometres across the Easter week.", kind: .distance, targetValue: 30, season: "EASTER", icon: "hare.fill"),
        .init(id: "spring", title: "Spring Reset", subtitle: "A fresh-air challenge for brighter days.", kind: .distance, targetValue: 35, season: "SPRING", icon: "leaf.fill"),
        .init(id: "may17", title: "17. mai Miles", subtitle: "Celebrate Norway with a festive week of movement.", kind: .distance, targetValue: 17, season: "17. MAI", icon: "flag.fill"),
        .init(id: "midsummer", title: "Midnight Sun", subtitle: "Make the most of the long Nordic summer days.", kind: .distance, targetValue: 50, season: "SUMMER", icon: "sun.max.fill"),
        .init(id: "summer-streak", title: "Summer Streak", subtitle: "Build consistency through a bright summer week.", kind: .sessions, targetValue: 5, season: "SUMMER", icon: "flame.fill"),
        .init(id: "back-to-routine", title: "Back to Routine", subtitle: "Reset your rhythm after summer.", kind: .sessions, targetValue: 5, season: "AUTUMN", icon: "arrow.triangle.2.circlepath"),
        .init(id: "autumn", title: "Autumn 40", subtitle: "Collect 40 km as the season changes.", kind: .distance, targetValue: 40, season: "AUTUMN", icon: "leaf.fill"),
        .init(id: "halloween", title: "Halloween Night Run", subtitle: "A spooky week of running before the final bell.", kind: .distance, targetValue: 31, season: "HALLOWEEN", icon: "moon.stars.fill"),
        .init(id: "black-friday", title: "Black Week 50", subtitle: "Skip the queue. Collect kilometres instead.", kind: .distance, targetValue: 50, season: "NOVEMBER", icon: "bolt.fill"),
        .init(id: "advent", title: "Advent Streak", subtitle: "Keep the routine alive through a busy December week.", kind: .sessions, targetValue: 5, season: "ADVENT", icon: "star.fill"),
        .init(id: "christmas", title: "Christmas Run", subtitle: "Move through Christmas week at your own pace.", kind: .distance, targetValue: 24, season: "CHRISTMAS", icon: "gift.fill"),
        .init(id: "romjul", title: "Romjul Reset", subtitle: "Fresh air and easy kilometres between Christmas and New Year.", kind: .distance, targetValue: 20, season: "CHRISTMAS", icon: "snowflake"),
        .init(id: "year-end", title: "Finish Strong", subtitle: "Close the year with one final push.", kind: .distance, targetValue: 50, season: "NEW YEAR", icon: "flag.checkered")
    ]
}


private struct OfficialChallengeAvatar: View {
    let url: URL?
    let fallback: String
    let size: CGFloat

    var body: some View {
        Group {
            if let url {
                ATHLTHStorageImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallbackAvatar
                    }
                }
            } else {
                fallbackAvatar
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var fallbackAvatar: some View {
        ZStack {
            Circle()
                .fill(ATHLTHTheme.accentSoft)

            Text(initials)
                .font(.system(size: size * 0.32, weight: .bold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
        }
    }

    private var initials: String {
        let words = fallback
            .split(separator: " ")
            .prefix(2)

        let value = words.compactMap(\.first).map(String.init).joined()
        return value.isEmpty ? "A" : value.uppercased()
    }
}
