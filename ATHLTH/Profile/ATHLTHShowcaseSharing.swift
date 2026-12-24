import SwiftUI

/// The sharing choice an achievement belongs to. The account decides per kind,
/// and the server hides an achievement until its own kind is shared.
enum ATHLTHShowcaseSharing: CaseIterable {
    case trophies, running, strength, performance

    /// The same groups as in athlth_read_profile_sections on the server. No
    /// default, so a new record kind must be placed in one of them.
    static func required(for item: ATHLTHShowcaseItem) -> Self {
        guard case .record(let kind) = item else { return .trophies }
        switch kind {
        case .fastest400M, .fastest800M, .fastest1K, .fastestMile, .fastest3K, .fastest5K, .fastest10K,
             .fastest15K, .fastest10Mile, .fastestHalfMarathon, .fastestMarathon, .longestRun,
             .bestRunningAveragePace, .fastestFiveMinutePace, .fastestTenMinutePace, .longestRunningDuration,
             .mostRunningElevationGain, .bestWeeklyRunningDistance, .mostRunsInWeek, .bestRunningMonth:
            return .running
        case .strengthBenchPress, .strengthBackSquat, .strengthDeadlift, .strengthShoulderPress,
             .strengthPullUps, .strengthDips, .strengthChinUps, .strengthFrontSquat, .strengthWorkoutCount,
             .longestStrengthWorkout, .strengthMostSets, .strengthMostReps, .strengthMostExercises,
             .strengthHeaviestSet, .strengthEstimatedOneRM, .strengthWorkoutVolume, .strengthBestRepPR,
             .strengthLifetimeVolume, .strengthBestWeeklyVolume, .strengthMostCalories, .strengthBestSingleSetVolume,
             .strengthBestExerciseVolume, .strengthMostRepsInSet, .strengthLongestTimedSet, .strengthMostWorkoutsInWeek:
            return .strength
        case .longestRide, .longestWalkOrHike, .bestWalkingAveragePace, .longestSwim, .longestWorkout,
             .longestHIITWorkout, .longestRowingWorkout, .longestEllipticalWorkout, .longestStairClimbingWorkout,
             .longestYogaWorkout, .longestCoreWorkout, .mostStepsInWorkout, .mostActiveCalories:
            return .performance
        }
    }

    /// What friends cannot see yet. A private profile is a choice, not a gap.
    static func missing(for items: [ATHLTHShowcaseItem], privacy: SocialPrivacySettings?) -> [Self] {
        guard let privacy, privacy.profileVisibility != "private" else { return [] }
        let needed = Set(items.map(required))
        return allCases.filter { needed.contains($0) && !$0.isShared(in: privacy) }
    }

    func isShared(in privacy: SocialPrivacySettings) -> Bool {
        switch self {
        case .trophies: return privacy.shareTrophyCabinet
        case .running: return privacy.shareRunningPRs
        case .strength: return privacy.shareStrengthPRs
        case .performance: return privacy.sharePerformanceStats
        }
    }

    /// Friends only, also when the profile itself is public.
    func turnOn(in privacy: inout SocialPrivacySettings) {
        switch self {
        case .trophies: privacy.shareTrophyCabinet = true; privacy.trophyCabinetVisibility = "friends"
        case .running: privacy.shareRunningPRs = true; privacy.runningPRsVisibility = "friends"
        case .strength: privacy.shareStrengthPRs = true; privacy.strengthPRsVisibility = "friends"
        case .performance: privacy.sharePerformanceStats = true; privacy.performanceStatsVisibility = "friends"
        }
    }

    var title: String {
        switch self {
        case .trophies: return ATHLTHLocalization.choose(english: "medals and trophies", norwegian: "medaljer og pokaler")
        case .running: return ATHLTHLocalization.choose(english: "running records", norwegian: "løperekorder")
        case .strength: return ATHLTHLocalization.choose(english: "strength records", norwegian: "styrkerekorder")
        case .performance: return ATHLTHLocalization.choose(english: "other records", norwegian: "andre rekorder")
        }
    }

    static func question(_ missing: [Self]) -> String {
        let titles = missing.map(\.title)
        let and = ATHLTHLocalization.choose(english: " and ", norwegian: " og ")
        let list = titles.count > 1 ? titles.dropLast().joined(separator: ", ") + and + (titles.last ?? "") : titles.first ?? ""
        return ATHLTHLocalization.choose(
            english: "Friends can see your \(list) on your profile and when you compare. New ones may also appear in their feed. Nobody else sees them. You can turn this off under Customize profile.",
            norwegian: "Venner kan se \(list) på profilen din og når dere sammenligner. Nye kan også vises i feeden deres. Ingen andre ser dem. Du kan slå det av under Tilpass profil.")
    }

    @MainActor
    static func share(_ missing: [Self], owner: UUID, social: SocialStore, trophies: TrophyStore) async -> Bool {
        guard var updated = social.privacy, updated.userID == owner else { return false }
        missing.forEach { $0.turnOn(in: &updated) }
        guard case .success = await social.updatePrivacy(updated), social.privacy?.userID == owner else { return false }
        do {
            try await ATHLTHSharedProfileService.setVisible(true, section: .achievements, owner: owner)
        } catch {
            return false
        }
        if social.privacy?.shareTrophyCabinet == true, trophies.ownsShowcase(for: owner) {
            await social.syncOwnTrophies(trophies.showcaseTrophies)
        }
        return true
    }
}

/// Says that friends cannot see an achievement, and asks before sharing it.
struct ATHLTHShowcaseSharingRow: View {
    let items: [ATHLTHShowcaseItem]
    /// The row on the profile can be put away. In an opened achievement it stays.
    var canBePutAway = false
    /// Only added while the row is shown, so a hidden row leaves no gap.
    var topSpacing: CGFloat = 0
    var bottomSpacing: CGFloat = 0

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var trophies: TrophyStore
    @State private var asking = false
    @State private var saving = false
    @State private var failed = false
    @State private var putAway = true

    private static let putAwayKey = "showcaseSharingPutAway"
    private var owner: UUID { session.profile.userID }

    private var hidesEverything: Bool {
        guard let privacy = social.privacy else { return true }
        return !items.contains { ATHLTHShowcaseSharing.required(for: $0).isShared(in: privacy) }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        let missing = ATHLTHShowcaseSharing.missing(for: items, privacy: social.privacy?.userID == owner ? social.privacy : nil)
        VStack(spacing: 0) {
            if session.signedIn, !missing.isEmpty, !(canBePutAway && putAway) {
                Button { asking = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: failed ? "exclamationmark.triangle" : "eye.slash").accessibilityHidden(true)
                        Text(failed ? tr("Could not save. Try again.", "Kunne ikke lagre. Prøv igjen.")
                                    : hidesEverything
                                        ? tr("Friends cannot see this yet", "Venner ser ikke dette ennå")
                                        : tr("Friends cannot see all of this", "Venner ser ikke alt dette"))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        if saving {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(tr("Show to friends", "Vis til venner"))
                                .fontWeight(.semibold)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(ATHLTHPlanDesign.accentInk.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, topSpacing)
                .padding(.bottom, bottomSpacing)
                .disabled(saving)
                .confirmationDialog(tr("Show to friends?", "Vis til venner?"), isPresented: $asking, titleVisibility: .visible) {
                    Button(tr("Show to friends", "Vis til venner")) { share(missing) }
                    if canBePutAway {
                        Button(tr("Do not ask again", "Ikke spør igjen")) {
                            putAway = true
                            AccountLocalStorage.write(true, name: Self.putAwayKey, userID: owner)
                        }
                    }
                    Button(tr("Cancel", "Avbryt"), role: .cancel) {}
                } message: {
                    Text(ATHLTHShowcaseSharing.question(missing))
                }
            }
        }
        .task(id: owner) {
            putAway = AccountLocalStorage.read(Bool.self, name: Self.putAwayKey, userID: owner) ?? false
        }
    }

    private func share(_ missing: [ATHLTHShowcaseSharing]) {
        guard !saving else { return }
        let account = owner
        saving = true
        failed = false
        Task { @MainActor in
            let saved = await ATHLTHShowcaseSharing.share(missing, owner: account, social: social, trophies: trophies)
            saving = false
            failed = !saved && account == owner
        }
    }
}

/// The achievements a friend may see, ready for the same shelf as the owner's.
struct ATHLTHVisitedShowcase {
    let items: [ATHLTHShowcaseItem]
    let values: [ProfileFeaturedRecordKind: String]
    let awards: [TrophyProgressItem]

    init(selection: [String], records: [String: String], trophies: [SocialTrophyShowcaseItem]) {
        let chosen = selection.isEmpty
            ? trophies.prefix(ATHLTHShowcaseItem.limit).map { ATHLTHShowcaseItem.award($0.trophyID) }
            : ATHLTHShowcaseItem.decode(selection.joined(separator: ","))
        var values: [ProfileFeaturedRecordKind: String] = [:]
        for (key, value) in records where !value.isEmpty && value != "—" {
            if let kind = ProfileFeaturedRecordKind(rawValue: key) { values[kind] = value }
        }
        let awards = trophies.map(\.progressItem).filter { !$0.isPrivateGoalAward }
        // Something hidden or not loaded leaves no empty place behind.
        items = chosen.filter { item in
            switch item {
            case .record(let kind): return values[kind] != nil
            case .award(let id): return awards.contains { $0.id == id }
            }
        }
        self.values = values
        self.awards = awards
    }
}

extension SocialTrophyShowcaseItem {
    /// Text was saved in the owner's language, so the known series is used for
    /// title and category, and the metal is read in both languages.
    var progressItem: TrophyProgressItem {
        let series = TrophyCatalog.allSeries.first { $0.id == trophyID }
        let metal = Self.matching(rarity, in: TrophyRarity.allCases) { $0.title } ?? .core
        let group = series?.category
            ?? Self.matching(category, in: TrophyCategory.allCases) { $0.title } ?? .signature
        return TrophyProgressItem(
            id: trophyID, title: series?.title ?? title, subtitle: series?.subtitle ?? "",
            category: group, verificationSource: series?.verificationSource ?? .athlth,
            systemImage: series?.systemImage ?? systemImage,
            currentValue: 1, nextTargetValue: nil,
            currentStage: TrophyStageDefinition(id: "shared", title: stageLabel, threshold: 1, displayTarget: "", rarity: metal),
            nextStage: nil, highestRarity: metal, unlockedAt: unlockedAt,
            goalID: nil, journeyMilestonesCompleted: nil, journeyMilestonesTotal: nil)
    }

    private static func matching<Value>(_ text: String, in values: [Value], title: (Value) -> String) -> Value? {
        for norwegian in [true, false] {
            if let match = values.first(where: { value in
                ATHLTHLocalization.inLanguage(norwegian: norwegian) { title(value) } == text
            }) { return match }
        }
        return nil
    }
}

/// A friend who has not shared anything yet, instead of a row of empty cards.
struct ATHLTHProfileNothingSharedCard: View {
    let name: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "figure.run")
                .font(.title3)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .accessibilityHidden(true)
            Text(ATHLTHLocalization.choose(
                english: "\(ATHLTHProfileVisitorText.shortName(name)) has not shared anything with friends yet",
                norwegian: "\(ATHLTHProfileVisitorText.shortName(name)) har ikke delt noe med venner ennå"))
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(18)
        .frame(maxWidth: .infinity)
        .athlthTrainPaper()
    }
}

/// The profile photo in full size.
struct ATHLTHProfilePhotoView: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let name: String

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ATHLTHStorageImage(url: url, maxPixelSize: 1800) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Profile photo of \(name)", norwegian: "Profilbildet til \(name)"))
                case .failure:
                    Image(systemName: "photo").font(.largeTitle).foregroundStyle(.white.opacity(0.6))
                default:
                    ProgressView().tint(.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(16)
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
            .padding(16)
        }
        .preferredColorScheme(.dark)
    }
}
