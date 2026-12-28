import SwiftUI

/// A single consistent award renderer in profile, collection, details
/// and unlock animations. The previous Core/Rare/Epic/Signature variants
/// mixed shields, flat SF trophy icons and dark badges.
struct ATHLTHTrophyCoreView: View {
    let trophy: TrophyProgressItem
    var size: CGFloat = 112
    var showLabel = false
    var revealRarity: TrophyRarity? = nil
    var inscription: TrophyInscription? = nil
    var athleteName: String? = nil

    var body: some View {
        VStack(spacing: showLabel ? 8 : 0) {
            Group {
                if trophy.isPrestigeTrophy {
                    ATHLTHGoldPrestigeCupArtwork(
                        size: size,
                        isUnlocked: trophy.isUnlocked,
                        engravedName: inscription?.athlete ?? athleteName
                    )
                } else {
                    ATHLTHMetalMedalArtwork(
                        trophy: trophy,
                        size: size,
                        rarityOverride: revealRarity
                    )
                    .frame(width: size, height: size * 1.10)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                trophy.isUnlocked
                    ? "\(trophy.title), \(trophy.stageLabel), \(trophy.isPrestigeTrophy ? ATHLTHLocalization.choose(english: "gold trophy", norwegian: "gullpokal") : ATHLTHMedalMetal(rarity: revealRarity ?? trophy.displayRarity).title)"
                    : "\(trophy.title), \(ATHLTHLocalization.choose(english: "Locked", norwegian: "Låst"))"
            )

            if showLabel {
                VStack(spacing: 2) {
                    Text(trophy.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .multilineTextAlignment(.center)

                    Text(trophy.isPrestigeTrophy
                         ? ATHLTHLocalization.choose(
                             english: "Prestige trophy", norwegian: "Prestisjepokal"
                           )
                         : ATHLTHMedalMetal(rarity: revealRarity ?? trophy.displayRarity).title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

struct TrophyCollectionView: View {
    @EnvironmentObject private var trophies: TrophyStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var profileRecords: ATHLTHProfileRecordSyncStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @State private var opened: ATHLTHAwardSheet.Target?
    @State private var localRecordValues: [ProfileFeaturedRecordKind: String] = [:]
    private let stats: ProfilePerformanceStats?
    private let healthRecords: [HealthPersonalRecord]
    private let performanceWorkouts: [WorkoutSummary]

    @State private var selectedTab:
        TrophyHubTab
    @State private var filter:
        TrophyCollectionFilter = .all
 
    init(
        startInCabinet: Bool = false,
        replacingTrophyID: String? = nil,
        stats: ProfilePerformanceStats? = nil,
        healthRecords: [HealthPersonalRecord] = [],
        performanceWorkouts: [WorkoutSummary] = []
    ) {
        self.stats = stats
        self.healthRecords = healthRecords
        self.performanceWorkouts = performanceWorkouts
        _selectedTab = State(initialValue: .records)
        // Existing entry points can still open the cabinet directly.
        // All selection is handled in the display case above the tabs.
    }

    private var filtered:
        [TrophyProgressItem] {
        switch filter {
        case .all:
            return trophies.trophies
                .filter {
                    !$0.isPrestigeTrophy
                }
        case .category(
            let category
        ):
            return trophies.trophies
                .filter {
                    !$0.isPrestigeTrophy &&
                    $0.category ==
                        category
                }
        }
    }

    private var prestige:
        [TrophyProgressItem] {
        trophies.prestigeTrophies
    }

    private var owner: UUID { session.profile.userID }
    private var canEdit: Bool {
        session.signedIn && profileRecords.ownsSelection(for: owner) && trophies.ownsShowcase(for: owner)
    }
    private var selection: [ATHLTHShowcaseItem] {
        guard canEdit else { return [] }
        return profileRecords.showcaseSelection(legacyAwards: trophies.showcaseIDs)
    }
    private var recordValues: [ProfileFeaturedRecordKind: String] {
        guard canEdit else { return [:] }
        return Dictionary(uniqueKeysWithValues: ProfileFeaturedRecordKind.allCases.map { kind in
            (kind, profileRecords.value(for: kind, local: localRecordValues[kind] ?? "—"))
        })
    }
    private func available(_ value: String?) -> Bool {
        guard let value else { return false }
        return !value.isEmpty && value != "—" && value != "-"
    }

    private func refreshRecords() async {
        let userID = owner
        guard session.signedIn, profileRecords.ownsSelection(for: userID) else { return }
        await profileRecords.refresh(userID: userID)
        guard session.signedIn, owner == userID, !Task.isCancelled,
              strength.isLoaded(for: userID) else { return }
        let strengthRecords = strength.personalRecords
        let repRecords = strength.repPersonalRecords
        let history = strength.workoutHistory
        localRecordValues = Dictionary(uniqueKeysWithValues: ProfileFeaturedRecordKind.allCases.map { kind in
            (kind, kind.displayValue(healthRecords: healthRecords, stats: stats,
                strengthRecords: strengthRecords, strengthRepRecords: repRecords,
                performanceWorkouts: performanceWorkouts, strengthWorkouts: history))
        })
    }

    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: 18
            ) {
                if canEdit {
                    // The display case is the only place the chosen four are
                    // listed; the tabs below are the library to pick from.
                    ATHLTHShowcaseDisplayCase(items: selection, recordValues: recordValues, awards: trophies.trophies) { item in
                        if let item { opened = .item(item) } else { opened = .add }
                    }
                    premiumTabControl

                    switch selectedTab {
                    case .records:
                        recordsContent
                    case .collection:
                        collectionContent
                    case .trophies:
                        trophiesContent
                    }
                    if profileRecords.lastSyncError != nil || trophies.lastCloudSyncIssue != nil {
                        Label(ATHLTHLocalization.choose(english: "Account sync pending. Your local choices are saved.", norwegian: "Kontosynk venter. Dine lokale valg er lagret."), systemImage: "icloud.slash")
                            .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                } else if session.signedIn {
                    ProgressView(ATHLTHLocalization.choose(english: "Loading achievements", norwegian: "Laster utmerkelser"))
                } else {
                    ContentUnavailableView(ATHLTHLocalization.choose(english: "Sign in to view achievements", norwegian: "Logg inn for å se utmerkelser"), systemImage: "lock")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .background(ATHLTHTheme.canvasTop.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Achievements", norwegian: "Utmerkelser"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $opened) { target in
            ATHLTHAwardSheet(target: target, knownValues: recordValues, stats: stats,
                             healthRecords: healthRecords, performanceWorkouts: performanceWorkouts)
        }
        .task(id: owner) { localRecordValues = [:]; opened = nil; await refreshRecords() }
        .onChange(of: strength.isLoaded(for: owner)) { _, loaded in
            if loaded { Task { await refreshRecords() } }
        }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { opened = nil; localRecordValues = [:] } }
    }

    private var premiumTabControl:
        some View {
        HStack(spacing: 6) {
            ForEach(
                TrophyHubTab.allCases
            ) { tab in
                Button {
                    withAnimation(
                        .snappy(
                            duration: 0.20
                        )
                    ) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.title)
                        if chosenCount(tab) > 0 {
                            Text("\(chosenCount(tab))")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(ATHLTHGearStage.midnight)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(ATHLTHGearStage.gold, in: Circle())
                                .accessibilityLabel(ATHLTHLocalization.choose(
                                    english: "\(chosenCount(tab)) on your profile",
                                    norwegian: "\(chosenCount(tab)) vises på profilen"))
                        }
                    }
                        .font(
                            .system(
                                size: 12,
                                weight:
                                    .semibold
                            )
                        )
                        .minimumScaleFactor(
                            0.80
                        )
                        .lineLimit(1)
                        .foregroundStyle(
                            selectedTab ==
                                tab
                                ? Color.white
                                : ATHLTHTheme
                                    .primaryText
                        )
                        .frame(
                            maxWidth:
                                .infinity
                        )
                        .frame(height: 44)
                        .background(
                            selectedTab ==
                                tab
                                ? Color(
                                    red: 0.12,
                                    green: 0.13,
                                    blue: 0.17
                                )
                                : Color.clear,
                            in:
                                RoundedRectangle(
                                    cornerRadius:
                                        15,
                                    style:
                                        .continuous
                                )
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(
            Color.black.opacity(0.055),
            in: RoundedRectangle(
                cornerRadius: 19,
                style: .continuous
            )
        )
    }

    /// Chosen ones first, then earned, then the rest, so they are found at once.
    private func ordered(_ items: [TrophyProgressItem]) -> [TrophyProgressItem] {
        let chosen = items.filter { selection.contains(.award($0.id)) }
        let others = items.filter { !selection.contains(.award($0.id)) }
        return chosen + others.filter(\.isUnlocked) + others.filter { !$0.isUnlocked }
    }

    private func chosenCount(_ tab: TrophyHubTab) -> Int {
        selection.filter { item in
            switch item {
            case .record:
                return tab == .records
            case .award(let id):
                let isTrophy = prestige.contains { $0.id == id }
                return tab == (isTrophy ? .trophies : .collection)
            }
        }.count
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 10, alignment: .top)]
    }

    private func countLine(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(ATHLTHTheme.mutedText)
    }

    private func unlockedLine(_ items: [TrophyProgressItem]) -> some View {
        let unlocked = items.filter(\.isUnlocked).count
        return countLine(ATHLTHLocalization.choose(
            english: "\(unlocked) of \(items.count) unlocked",
            norwegian: "\(unlocked) av \(items.count) låst opp"))
    }

    @ViewBuilder
    private var collectionContent: some View {
        filters
        unlockedLine(filtered)
        LazyVGrid(columns: gridColumns, spacing: 10) {
            ForEach(ordered(filtered)) { awardTile($0) }
        }
    }

    @ViewBuilder
    private var trophiesContent: some View {
        unlockedLine(prestige)
        LazyVGrid(columns: gridColumns, spacing: 10) {
            ForEach(ordered(prestige)) { awardTile($0) }
        }
    }

    /// Medals, trophies and records open in the same card.
    private func awardTile(_ trophy: TrophyProgressItem) -> some View {
        Button { opened = .item(.award(trophy.id)) } label: {
            ATHLTHAwardTile(
                title: trophy.title,
                detail: trophy.stageLabel,
                isShown: selection.contains(.award(trophy.id)),
                progress: trophy.isComplete ? nil : trophy.progress,
                footer: trophy.isComplete
                    ? ATHLTHLocalization.choose(english: "Unlocked", norwegian: "Låst opp")
                    : (trophy.concreteProgressText ?? ATHLTHLocalization.choose(english: "Locked", norwegian: "Låst"))
            ) {
                ATHLTHTrophyCoreView(
                    trophy: trophy,
                    size: 62,
                    inscription: trophies.inscription(for: trophy.id)
                )
            }
        }
        .buttonStyle(.plain)
    }

    private func recordTile(_ kind: ProfileFeaturedRecordKind) -> some View {
        let isSet = available(recordValues[kind])
        return Button { opened = .item(.record(kind)) } label: {
            ATHLTHAwardTile(
                title: isSet ? (recordValues[kind] ?? "—") : "—",
                detail: kind.showcaseTitle,
                isShown: selection.contains(.record(kind)),
                progress: isSet ? nil : 0,
                footer: isSet
                    ? ATHLTHLocalization.choose(english: "Personal record", norwegian: "Personlig rekord")
                    : ATHLTHLocalization.choose(english: "Not set yet", norwegian: "Ikke satt ennå")
            ) {
                ATHLTHRecordMark(kind: kind, size: 62)
            }
        }
        .buttonStyle(.plain)
    }

    /// Every record has a card; the ones not yet set are shown locked.
    private var recordsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            let all = ProfileFeaturedRecordKind.allCases
            let recorded = all.filter { available(recordValues[$0]) }
            countLine(ATHLTHLocalization.choose(
                english: "\(recorded.count) of \(all.count) set",
                norwegian: "\(recorded.count) av \(all.count) satt"))
            ForEach(ProfileRecordGroup.allCases) { group in
                let inGroup = all.filter { $0.group == group }
                let chosen = inGroup.filter { selection.contains(.record($0)) }
                let others = inGroup.filter { !selection.contains(.record($0)) }
                let kinds = chosen + others.filter { available(recordValues[$0]) }
                    + others.filter { !available(recordValues[$0]) }
                if !kinds.isEmpty {
                    Text(group.title)
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    LazyVGrid(columns: gridColumns, spacing: 10) {
                        ForEach(kinds) { recordTile($0) }
                    }
                }
            }
        }
    }

    private var filters:
        some View {
        ScrollView(
            .horizontal,
            showsIndicators: false
        ) {
            HStack(spacing: 8) {
                ForEach(
                    TrophyCollectionFilter
                        .allCases
                ) { option in
                    Button {
                        withAnimation(
                            .snappy
                        ) {
                            filter =
                                option
                        }
                    } label: {
                        Text(
                            option.title
                        )
                        .font(
                            .caption
                                .weight(
                                    .semibold
                                )
                        )
                        .foregroundStyle(
                            filter == option
                                ? .white
                                : ATHLTHTheme
                                    .primaryText
                        )
                        .padding(
                            .horizontal,
                            13
                        )
                        .padding(
                            .vertical,
                            8
                        )
                        .background(
                            filter == option
                                ? Color(
                                    red: 0.16,
                                    green: 0.18,
                                    blue: 0.25
                                )
                                : Color.white
                                    .opacity(0.88),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// One card for records, medals and trophies, so all three tabs have the same
/// size and reading order: piece, name, detail, status.
private struct ATHLTHAwardTile<Piece: View>: View {
    let title: String
    let detail: String
    let isShown: Bool
    /// Nil once earned.
    let progress: Double?
    let footer: String
    @ViewBuilder let piece: Piece

    var body: some View {
        VStack(spacing: 6) {
            Label(ATHLTHLocalization.choose(english: "On profile", norwegian: "På profilen"), systemImage: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
                .foregroundStyle(ATHLTHGearStage.midnight)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(ATHLTHGearStage.gold, in: Capsule())
                .opacity(isShown ? 1 : 0)
                .accessibilityHidden(!isShown)
            piece
                .frame(width: 76, height: 72)
                .opacity(progress == nil ? 1 : 0.55)
            Text(title)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail)
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.center)
            ProgressView(value: min(1, max(0, progress ?? 0)))
                .tint(ATHLTHTheme.premiumGold)
                .opacity(progress == nil ? 0 : 1)
                .accessibilityHidden(progress == nil)
            Text(footer)
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(isShown ? Color(red: 1.0, green: 0.976, blue: 0.925) : Color.white,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isShown ? ATHLTHGearStage.gold : Color.black.opacity(0.06),
                              lineWidth: isShown ? 2 : 0.8)
        }
        .shadow(color: .black.opacity(0.04), radius: 10, y: 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private enum TrophyHubTab:
    String,
    CaseIterable,
    Identifiable {
    case records
    case collection
    case trophies

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .collection:
            return ATHLTHLocalization.choose(
                english: "Medals",
                norwegian: "Medaljer"
            )
        case .trophies:
            return ATHLTHLocalization.choose(
                english: "Trophies",
                norwegian: "Pokaler"
            )
        case .records:
            return ATHLTHLocalization.choose(english: "Records", norwegian: "Rekorder")
        }
    }
}

struct TrophyDetailView: View {
    @EnvironmentObject private var trophies: TrophyStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var profileRecords: ATHLTHProfileRecordSyncStore
    @State private var awardShare: ATHLTHSharePayload?

    let trophyID: String

    @State private var sharingToATHLTH = false
    @State private var shareSucceeded = false
    @State private var shareError: String?
    @State private var inscription:
        TrophyInscription?
    @State private var shelfFeedback =
        0
    @State private var choosingReplacement = false

    private var trophy: TrophyProgressItem? {
        trophies.trophies.first { $0.id == trophyID }
    }

    private var history: [TrophyUnlockRecord] {
        trophies.unlocks
            .filter { $0.trophyID == trophyID }
            .sorted { $0.unlockedAt > $1.unlockedAt }
    }

    private var athleteName: String {
        let username =
            session.profile.username
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        if !username.isEmpty {
            return username
        }

        let displayName =
            session.profile.displayName
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        return displayName.isEmpty
            ? "ATHLTH ATHLETE"
            : displayName
    }

    var body: some View {
        Group {
            if let trophy {
                ScrollView {
                    VStack(spacing: 20) {
                        VStack(spacing: 16) {
                            ATHLTHTrophyCoreView(
                                trophy: trophy,
                                size: 190,
                                inscription:
                                    inscription,
                                athleteName:
                                    athleteName
                            )

                            VStack(spacing: 5) {
                                Text(trophy.title)
                                    .font(.largeTitle.bold())
                                    .multilineTextAlignment(.center)

                                if trophy.isPrestigeTrophy {
                                    Text(
                                        ATHLTHLocalization.choose(
                                            english:
                                                "GOLD TROPHY",
                                            norwegian:
                                                "GULLPOKAL"
                                        )
                                    )
                                    .font(.caption.bold())
                                    .tracking(1.2)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .premiumGold
                                    )
                                } else if trophy.stageLabel
                                    .lowercased() !=
                                    trophy.displayRarity
                                        .title
                                        .lowercased() {
                                    Text(
                                        trophy.stageLabel
                                            .uppercased()
                                    )
                                    .font(.caption.bold())
                                    .tracking(1.2)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                                }

                                Text(trophy.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.top, 12)

                        statusCard(trophy)
                        verificationCard(trophy)

                        if !history.isEmpty {
                            historyCard
                        }

                        if trophy.isUnlocked {
                            if !trophy.isPrivateGoalAward, session.signedIn,
                               trophies.ownsShowcase(for: session.profile.userID) {
                                Button {
                                    awardShare = .award(owner: session.profile.userID, trophy: trophy)
                                } label: {
                                    Label(ATHLTHLocalization.choose(english: "Share achievement", norwegian: "Del utmerkelse"), systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(ATHLTHTheme.accent)
                            }
                            if let unlock = history.first, !unlock.isPrivateGoalAward {
                                Button {
                                    Task {
                                        sharingToATHLTH = true
                                        defer {
                                            sharingToATHLTH = false
                                        }

                                        let shared =
                                            await social
                                                .shareTrophyUnlock(
                                                    unlock
                                                )

                                        shareSucceeded = shared
                                        shareError =
                                            shared
                                                ? nil
                                                : social.errorMessage
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        if sharingToATHLTH {
                                            ProgressView()
                                                .controlSize(.small)
                                        } else {
                                            Image(
                                                systemName:
                                                    shareSucceeded ||
                                                    isSharedInFeed(unlock)
                                                        ? "checkmark.circle.fill"
                                                        : "person.2.fill"
                                            )
                                        }

                                        Text(
                                            shareSucceeded ||
                                            isSharedInFeed(unlock)
                                                ? ATHLTHLocalization.choose(english: "Shared to ATHLTH", norwegian: "Delt i ATHLTH")
                                                : ATHLTHLocalization.choose(english: "Share to ATHLTH", norwegian: "Del i ATHLTH")
                                        )
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(ATHLTHTheme.accentDeep)
                                .disabled(
                                    sharingToATHLTH ||
                                    shareSucceeded ||
                                    isSharedInFeed(unlock)
                                )
                            }

                            if let shareError {
                                Text(shareError)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding()
                }
                .background(Color(.systemGroupedBackground).ignoresSafeArea())
                .navigationTitle(
                    trophy.isPrestigeTrophy
                        ? ATHLTHLocalization.choose(
                            english: "Trophy",
                            norwegian: "Pokal"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Achievement",
                            norwegian: "Medalje"
                        )
                )
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(
                    edge: .bottom,
                    spacing: 0
                ) {
                    showcaseStickyBar(
                        trophy
                    )
                }
            } else {
                ContentUnavailableView(ATHLTHLocalization.choose(english: "Trophy unavailable", norwegian: "Trofeet er utilgjengelig"), systemImage: "trophy")
            }
        }
        .sheet(item: $awardShare) { payload in ATHLTHShareSheet(payload: payload) }
        .task(id: trophyID) {
            guard let trophy,
                  trophy.isPrestigeTrophy,
                  trophy.isUnlocked
            else {
                inscription = nil
                return
            }

            if let cached =
                    trophies
                        .inscription(
                            for:
                                trophy.id
                        ) {
                inscription =
                    cached
                return
            }

            let resolution =
                await TrophyInscriptionAIService
                    .shared
                    .inscription(
                        trophyID:
                            trophy.id,
                        username:
                            athleteName,
                        achievementTitle:
                            trophy.title,
                        achievementDetail:
                            trophy.subtitle,
                        unlockedAt:
                            trophy.unlockedAt
                    )
            inscription =
                resolution.inscription

            if resolution.isPersisted {
                trophies
                    .cacheInscription(
                        resolution
                            .inscription,
                        for:
                            trophy.id
                    )
            }
        }
    }

    @ViewBuilder
    private func showcaseStickyBar(_ trophy: TrophyProgressItem) -> some View {
        if trophy.isUnlocked && !trophy.isPrivateGoalAward && session.signedIn &&
            trophies.ownsShowcase(for: session.profile.userID) &&
            profileRecords.ownsSelection(for: session.profile.userID) {
            let items = profileRecords.showcaseSelection(legacyAwards: trophies.showcaseIDs)
            let item = ATHLTHShowcaseItem.award(trophy.id)
            let selected = items.contains(item)
            let full = items.count >= ATHLTHShowcaseItem.limit
            Button {
                if !selected && full {
                    choosingReplacement = true
                } else {
                    saveShowcase(ATHLTHShowcaseItem.toggled(item, in: items))
                }
            } label: {
                Label(selected ? ATHLTHLocalization.choose(english: "Remove from showcase", norwegian: "Fjern fra utstilling") :
                      full ? ATHLTHLocalization.choose(english: "Swap onto profile", norwegian: "Bytt inn på profilen") :
                      ATHLTHLocalization.choose(english: "Show on profile", norwegian: "Vis på profil"),
                      systemImage: selected ? "minus.circle" : full ? "arrow.left.arrow.right" : "plus.circle")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accent)
            .confirmationDialog(
                ATHLTHLocalization.choose(english: "Replace which?", norwegian: "Hvilken skal ut?"),
                isPresented: $choosingReplacement,
                titleVisibility: .visible
            ) {
                ForEach(items) { old in
                    Button(showcaseName(old)) {
                        saveShowcase(ATHLTHShowcaseItem.replacing(old, with: item, in: items))
                    }
                }
            }
            .sensoryFeedback(.success, trigger: shelfFeedback)
            .padding(16)
            .background(.ultraThinMaterial)
        }
    }

    private func showcaseName(_ item: ATHLTHShowcaseItem) -> String {
        switch item {
        case .record(let kind):
            let value = profileRecords.value(for: kind, local: "—")
            return value == "—" ? kind.showcaseTitle : kind.showcaseTitle + " · " + value
        case .award(let id):
            return trophies.trophies.first { $0.id == id }?.title
                ?? ATHLTHLocalization.choose(english: "Achievement", norwegian: "Utmerkelse")
        }
    }

    private func saveShowcase(_ next: [ATHLTHShowcaseItem]) {
        let owner = session.profile.userID
        profileRecords.setShowcase(next)
        trophies.setShowcaseAwards(next.compactMap { if case .award(let id) = $0 { return id }; return nil }, owner: owner)
        shelfFeedback += 1
        // Friends see the new choice at once, as from the award card.
        if social.privacy?.userID == owner, social.privacy?.shareTrophyCabinet == true {
            let shown = trophies.showcaseTrophies
            Task { await social.syncOwnTrophies(shown) }
        }
    }

    private func isSharedInFeed(
        _ unlock: TrophyUnlockRecord
    ) -> Bool {
        social.feed.contains {
            $0.activity.actorID == social.currentUserID &&
            $0.activity.eventKey == "trophy-\(unlock.stageKey)"
        }
    }

    private func statusCard(_ trophy: TrophyProgressItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(trophy.isComplete
                     ? ATHLTHLocalization.choose(english: "Unlocked", norwegian: "Låst opp")
                     : ATHLTHLocalization.choose(english: "Progress", norwegian: "Fremgang"))
                    .font(.headline)

                Spacer()

                Text(
                    trophy.isPrestigeTrophy
                        ? ATHLTHLocalization.choose(
                            english:
                                "Gold Trophy",
                            norwegian:
                                "Gullpokal"
                        )
                        : trophy.displayRarity.title
                )
                    .font(.caption.bold())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        trophy.category.trophyAccent.opacity(0.12),
                        in: Capsule()
                    )
                    .foregroundStyle(trophy.category.trophyAccent)
            }

            if trophy.isComplete {
                if let unlockedAt = trophy.unlockedAt {
                    Label(
                        unlockedAt.formatted(.dateTime.day().month(.wide).year()),
                        systemImage: "checkmark.seal.fill"
                    )
                    .foregroundStyle(ATHLTHTheme.accent)
                }
            } else {
                HStack(
                    alignment: .center,
                    spacing: 14
                ) {
                    AchievementProgressRing(
                        progress:
                            trophy.progress,
                        rarity:
                            trophy.displayRarity,
                        lineWidth: 5
                    )
                    .frame(
                        width: 52,
                        height: 52
                    )
                    .padding(5)
                    .background(
                        Color.black
                            .opacity(0.78),
                        in: Circle()
                    )

                    GeometryReader {
                        proxy in
                        ZStack(
                            alignment:
                                .leading
                        ) {
                            Capsule()
                                .fill(
                                    Color.black
                                        .opacity(
                                            0.07
                                        )
                                )

                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors:
                                            trophy
                                                .displayRarity
                                                .progressPalette,
                                        startPoint:
                                            .leading,
                                        endPoint:
                                            .trailing
                                    )
                                )
                                .frame(
                                    width:
                                        proxy
                                            .size
                                            .width *
                                        trophy
                                            .progress
                                )
                        }
                    }
                    .frame(height: 8)
                }

                HStack {
                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(
                            "\(Int((trophy.progress * 100).rounded()))%"
                        )
                        .font(
                            .title3.bold()
                        )

                        if let progressText =
                                trophy
                                    .concreteProgressText {
                            Text(
                                progressText
                            )
                            .font(
                                .caption
                                    .weight(
                                        .semibold
                                    )
                            )
                            .foregroundStyle(
                                .secondary
                            )
                        }
                    }

                    Spacer()

                    if let next = trophy.nextStage {
                        Text(ATHLTHLocalization.format(
                            english: "Next · %@",
                            norwegian: "Neste · %@",
                            next.displayTarget
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let completed = trophy.journeyMilestonesCompleted,
               let total = trophy.journeyMilestonesTotal {
                Divider()

                HStack {
                    Label(ATHLTHLocalization.counted(
                            completed,
                            englishSingular: "milestone",
                            englishPlural: "milestones",
                            norwegianSingular: "milepæl",
                            norwegianPlural: "milepæler"
                        ), systemImage: "checkmark.circle.fill")
                    Spacer()
                    Text(ATHLTHLocalization.format(
                            english: "%d total",
                            norwegian: "%d totalt",
                            total
                        ))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding()
        .trophyDetailCard()
    }

    private func verificationCard(_ trophy: TrophyProgressItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Verification")
                .font(.headline)

            Label(
                trophy.verificationSource.title,
                systemImage: trophy.verificationSource.systemImage
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.accent)

            Text(verificationText(trophy.verificationSource))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .trophyDetailCard()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Evolution")
                .font(.headline)

            ForEach(history) { unlock in
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(unlock.category.trophyAccent.opacity(0.10))
                            .frame(width: 38, height: 38)

                        ATHLTHMarkShape()
                            .fill(unlock.category.trophyAccent)
                            .frame(width: 20, height: 15)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            historyStageTitle(
                                unlock
                            )
                        )
                            .font(.subheadline.weight(.semibold))
                        Text(unlock.unlockedAt.formatted(.dateTime.day().month(.abbreviated).year()))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(
                        historyRarity(
                            unlock
                        )
                        .title
                    )
                        .font(.caption2.bold())
                        .foregroundStyle(unlock.category.trophyAccent)
                }
            }
        }
        .padding()
        .trophyDetailCard()
    }

    private func historyRarity(
        _ unlock:
            TrophyUnlockRecord
    ) -> TrophyRarity {
        if let definition =
                TrophyCatalog
                    .allSeries
                    .first(
                        where: {
                            $0.id ==
                                unlock
                                    .trophyID
                        }
                    ),
           let stage =
                definition
                    .stages
                    .first(
                        where: {
                            unlock
                                .stageKey ==
                            "\(definition.id).stage.\($0.id)"
                        }
                    ) {
            return stage.rarity
        }

        if let trophy,
           !trophy
                .isPrestigeTrophy,
           unlock
                .stageKey ==
                "\(trophy.id).unlocked" {
            return trophy
                .displayRarity
        }

        return unlock.rarity
    }

    private func historyStageTitle(
        _ unlock:
            TrophyUnlockRecord
    ) -> String {
        if let definition =
                TrophyCatalog
                    .allSeries
                    .first(
                        where: {
                            $0.id ==
                                unlock
                                    .trophyID
                        }
                    ),
           let stage =
                definition
                    .stages
                    .first(
                        where: {
                            unlock
                                .stageKey ==
                            "\(definition.id).stage.\($0.id)"
                        }
                    ) {
            return stage.title
        }

        if let trophy,
           !trophy
                .isPrestigeTrophy,
           unlock
                .stageKey ==
                "\(trophy.id).unlocked" {
            return trophy
                .stageLabel
        }

        return unlock.stageTitle
    }

    private func verificationText(_ source: TrophyVerificationSource) -> String {
        switch source {
        case .appleHealth:
            return ATHLTHLocalization.choose(english: "Built from qualifying workout or sleep data stored in Apple Health.", norwegian: "Bygger på gyldige trenings- eller søvndata i Apple Health.")
        case .athlth:
            return ATHLTHLocalization.choose(english: "Built from training detail recorded directly inside ATHLTH.", norwegian: "Bygger på trening registrert i ATHLTH.")
        case .goal:
            return ATHLTHLocalization.choose(english: "Built from the milestones and completion state of an ATHLTH Goal.", norwegian: "Bygger på delmål og fullføring av et mål i ATHLTH.")
        case .challenge:
            return ATHLTHLocalization.choose(english: "Built from ATHLTH Challenge participation, verified results and final leaderboards.", norwegian: "Bygger på utfordringer, bekreftede resultater og endelige resultatlister.")
        case .mixed:
            return ATHLTHLocalization.choose(english: "Built from multiple verified ATHLTH data sources.", norwegian: "Bygger på flere bekreftede datakilder i ATHLTH.")
        }
    }
}

/// Quiet, collectible ATHLTH achievement moment. Native layouts keep the
/// earned medal, verification and accessibility correct for every award.
struct TrophyUnlockRevealView: View {
    @EnvironmentObject private var trophies: TrophyStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let unlock: TrophyUnlockRecord
    @State private var revealed = false
    @State private var inscription: TrophyInscription?

    private var trophy: TrophyProgressItem? {
        trophies.trophies.first { $0.id == unlock.trophyID }
    }

    private var metal: ATHLTHMedalMetal {
        ATHLTHMedalMetal(rarity: unlock.rarity)
    }

    private var accent: Color { metal.highlights[0] }

    private var athleteName: String {
        let username = session.profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !username.isEmpty { return username }
        let display = session.profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? "ATHLTH ATHLETE" : display
    }

    private var description: String {
        if unlock.trophyID == "strength.total-volume" {
            return ATHLTHLocalization.choose(
                english: "For consistent progress in strength training.",
                norwegian: "For konsekvent progresjon i styrketrening."
            )
        }
        switch unlock.category {
        case .strength:
            return ATHLTHLocalization.choose(english: "A new strength milestone.",
                                             norwegian: "En ny milepæl i styrketreningen.")
        case .consistency:
            return ATHLTHLocalization.choose(english: "For your commitment and progress.",
                                             norwegian: "For innsats og fremgang over tid.")
        case .walking, .endurance:
            return ATHLTHLocalization.choose(english: "For reaching a new milestone.",
                                             norwegian: "For en ny milepæl på veien videre.")
        case .recovery:
            return ATHLTHLocalization.choose(english: "For making recovery count.",
                                             norwegian: "For å prioritere restitusjonen.")
        case .goals:
            return ATHLTHLocalization.choose(english: "For reaching your next goal.",
                                             norwegian: "For å ha nådd et nytt mål.")
        case .challenges:
            return ATHLTHLocalization.choose(english: "For your challenge achievement.",
                                             norwegian: "For en prestasjon i en utfordring.")
        case .signature:
            return ATHLTHLocalization.choose(english: "An exceptional achievement.",
                                             norwegian: "En ekstraordinær prestasjon.")
        }
    }

    private var verification: String {
        if unlock.verificationSource == .athlth ||
           unlock.verificationSource == .mixed {
            return ATHLTHLocalization.choose(english: "Verified by ATHLTH",
                                             norwegian: "Verifisert av ATHLTH")
        }
        return ATHLTHLocalization.choose(
            english: "Verified via \(unlock.verificationSource.title)",
            norwegian: "Verifisert via \(unlock.verificationSource.title)"
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 700
            let medalSize = min(proxy.size.width * (compact ? 0.55 : 0.65),
                                compact ? 214 : 278)

            ZStack {
                backdrop

                VStack(spacing: 0) {
                    ScrollView(.vertical) {
                        content(compact: compact, medalSize: medalSize)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: max(proxy.size.height - (compact ? 92 : 110), 0))
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)

                    Button {
                        trophies.dismissCurrentReveal()
                    } label: {
                        HStack(spacing: 15) {
                            Spacer()
                            Text(ATHLTHLocalization.choose(english: "Continue",
                                                           norwegian: "Fortsett"))
                                .font(.system(size: 17, weight: .semibold))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 16, weight: .medium))
                            Spacer()
                        }
                        .foregroundStyle(Color(red: 0.12, green: 0.11, blue: 0.10))
                        .frame(maxWidth: .infinity, minHeight: compact ? 54 : 60)
                        .background(Color(red: 0.99, green: 0.98, blue: 0.96),
                                    in: Capsule())
                        .shadow(color: accent.opacity(0.13), radius: 17, y: 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trophy-unlock-continue")
                    .padding(.horizontal, 28)
                    .padding(.top, compact ? 8 : 12)
                    .padding(.bottom, compact ? 10 : 16)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if !reduceMotion && settings.achievementEffects != .off {
                withAnimation(.easeOut(duration: 0.6)) { revealed = true }
            } else {
                revealed = true
            }
            AchievementUnlockFeedback.play(
                rarity: unlock.rarity,
                soundEnabled: settings.achievementUnlockSoundsEnabled,
                hapticsEnabled: settings.achievementUnlockHapticsEnabled
            )
        }
        .task(id: unlock.stageKey) {
            guard unlock.isPrestigeTrophy, let trophy, trophy.isUnlocked else {
                inscription = nil
                return
            }
            if let cached = trophies.inscription(for: trophy.id) {
                inscription = cached
                return
            }
            let result = await TrophyInscriptionAIService.shared.inscription(
                trophyID: trophy.id, username: athleteName,
                achievementTitle: trophy.title, achievementDetail: trophy.subtitle,
                unlockedAt: unlock.unlockedAt
            )
            inscription = result.inscription
            if result.isPersisted {
                trophies.cacheInscription(result.inscription, for: trophy.id)
            }
        }
    }

    private func content(compact: Bool, medalSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                ATHLTHMarkShape()
                    .fill(accent.opacity(0.94))
                    .frame(width: 33, height: 25)
                Text("ATHLTH")
                    .font(.system(size: 10, weight: .medium))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.90))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("ATHLTH")
            .padding(.top, compact ? 14 : 28)

            Spacer(minLength: compact ? 12 : 26)

            VStack(spacing: 13) {
                Text(ATHLTHLocalization.choose(
                    english: unlock.isPrestigeTrophy
                        ? "NEW ATHLTH TROPHY" : "NEW ATHLTH ACHIEVEMENT",
                    norwegian: unlock.isPrestigeTrophy
                        ? "NY ATHLTH-POKAL" : "NY ATHLTH-UTMERKELSE"
                ))
                    .font(.system(size: 10.5, weight: .medium))
                    .tracking(2.5)
                    .foregroundStyle(accent.opacity(0.95))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Capsule().fill(accent.opacity(0.75))
                    .frame(width: 25, height: 1)
            }

            Spacer(minLength: compact ? 12 : 26)

            Group {
                if let trophy {
                    ATHLTHTrophyCoreView(
                        trophy: trophy,
                        size: medalSize,
                        revealRarity: unlock.rarity,
                        inscription: inscription,
                        athleteName: athleteName
                    )
                } else {
                    ATHLTHMintedBrandSeal(
                        size: medalSize,
                        metal: metal
                    )
                }
            }
            .shadow(color: accent.opacity(0.18), radius: 26, y: 8)
            .scaleEffect(revealed ? 1 : 0.97)
            .opacity(revealed ? 1 : 0)
            .accessibilityIdentifier("trophy-unlock-artwork")

            Spacer(minLength: compact ? 16 : 23)

            VStack(spacing: compact ? 8 : 11) {
                Text(unlock.displayTitle)
                    .font(.system(size: compact ? 28 : 36, weight: .bold))
                    .tracking(-0.8)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.68)
                    .accessibilityAddTraits(.isHeader)

                Text(unlock.stageTitle.uppercased())
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                    .tracking(4.3)
                    .foregroundStyle(accent)

                Capsule().fill(.white.opacity(0.20))
                    .frame(width: 34, height: 1)
                    .padding(.top, compact ? 2 : 7)

                Text(description)
                    .font(.system(size: compact ? 13 : 15))
                    .foregroundStyle(.white.opacity(0.69))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(3)
                    .padding(.top, 5)
            }
            .frame(maxWidth: .infinity)

            Spacer(minLength: compact ? 14 : 25)

            HStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: compact ? 22 : 25))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(verification)
                        .font(.system(size: compact ? 13 : 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.89))
                    Text(unlock.unlockedAt.formatted(
                        .dateTime.day().month(.wide).year()
                    ))
                        .font(.system(size: compact ? 12 : 13))
                        .foregroundStyle(.white.opacity(0.54))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: compact ? 65 : 75)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(reduceTransparency ? 0.11 : 0.045))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.8)
            }
            .padding(.horizontal, 24)

            Spacer(minLength: compact ? 8 : 16)
        }
        .padding(.horizontal, 16)
    }

    private var backdrop: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.094, green: 0.084, blue: 0.078),
                        Color(red: 0.071, green: 0.065, blue: 0.061),
                        Color(red: 0.02, green: 0.022, blue: 0.026)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                if !reduceTransparency {
                    RadialGradient(
                        colors: [accent.opacity(0.18),
                                 accent.opacity(0.045), .clear],
                        center: .center,
                        startRadius: 12,
                        endRadius: proxy.size.width * 0.66
                    )
                    .frame(width: proxy.size.width * 1.35,
                           height: proxy.size.width * 1.4)
                    .offset(y: -proxy.size.height * 0.10)

                    Rectangle()
                        .fill(LinearGradient(
                            colors: [.clear, accent.opacity(0.24),
                                     accent.opacity(0.09), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: proxy.size.width * 1.6, height: 92)
                        .blur(radius: 35)
                        .rotationEffect(.degrees(24))
                        .offset(y: -proxy.size.height * 0.16)
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.09),
                             .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

enum TrophyCollectionFilter: Hashable, Identifiable, CaseIterable {
    case all
    case category(TrophyCategory)

    static var allCases: [TrophyCollectionFilter] {
        [.all] +
        TrophyCategory
            .allCases
            .filter {
                $0 != .signature
            }
            .map {
                .category($0)
            }
    }

    var id: String {
        switch self {
        case .all: return "all"
        case .category(let category): return category.rawValue
        }
    }

    var title: String {
        switch self {
        case .all:
            return ATHLTHLocalization.choose(
                english: "All",
                norwegian: "Alle"
            )
        case .category(let category): return category.title
        }
    }
}

private extension TrophyCategory {
    var trophyAccent: Color {
        switch self {
        case .signature:
            return ATHLTHTheme
                .premiumGold

        case .walking,
             .endurance,
             .strength,
             .consistency,
             .goals,
             .recovery,
             .challenges:
            return Color(
                red: 0.24,
                green: 0.27,
                blue: 0.30
            )
        }
    }

}

private extension View {
    func trophyDetailCard() -> some View {
        self
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.primary.opacity(0.05), lineWidth: 1)
            }
    }
}
