import SwiftUI

extension ProfileFeaturedRecordKind {
    /// The distance itself is the icon of a fastest time.
    var distanceMark: (number: String, unit: String)? {
        switch self {
        case .fastest400M: return ("400", "M")
        case .fastest800M: return ("800", "M")
        case .fastest1K: return ("1", "KM")
        case .fastestMile: return ("1", "MILE")
        case .fastest3K: return ("3", "KM")
        case .fastest5K: return ("5", "KM")
        case .fastest10K: return ("10", "KM")
        case .fastest15K: return ("15", "KM")
        case .fastest10Mile: return ("10", "MILES")
        case .fastestHalfMarathon: return ("21", "KM")
        case .fastestMarathon: return ("42", "KM")
        default: return nil
        }
    }

    /// Says what was best, also where the icon already shows the distance.
    var showcaseTitle: String {
        switch self {
        case .fastestHalfMarathon:
            return ATHLTHLocalization.choose(english: "Fastest half marathon", norwegian: "Raskeste halvmaraton")
        case .fastestMarathon:
            return ATHLTHLocalization.choose(english: "Fastest marathon", norwegian: "Raskeste maraton")
        default:
            return title
        }
    }
}

/// A record as a struck piece in black and gold, the same material as the
/// profile plate. Small sizes use a plate without lettering so it stays clear.
struct ATHLTHRecordMark: View {
    let kind: ProfileFeaturedRecordKind
    var size: CGFloat = 44
    /// Struck into the large piece, with the name of the record along its edge.
    var value: String?

    private var isLarge: Bool { size >= 80 }
    private static let gold = LinearGradient(
        colors: [Color(red: 1.00, green: 0.94, blue: 0.74), Color(red: 0.94, green: 0.75, blue: 0.43),
                 Color(red: 0.73, green: 0.52, blue: 0.23)],
        startPoint: .top, endPoint: .bottom)

    var body: some View {
        Image(isLarge ? "ATHLTHRecordPlate" : "ATHLTHRecordPlateSmall")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(Circle())
            .overlay {
                if isLarge, let value {
                    inscription(value)
                } else {
                    content.foregroundStyle(Self.gold)
                }
            }
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                if !isLarge, kind.distanceMark != nil {
                    // The stopwatch marks a time, not a distance that was covered.
                    Image(systemName: "stopwatch.fill")
                        .font(.system(size: size * 0.21, weight: .semibold))
                        .foregroundStyle(Self.gold)
                        .frame(width: size * 0.38, height: size * 0.38)
                        .background(Color(red: 0.07, green: 0.09, blue: 0.13), in: Circle())
                        .overlay { Circle().strokeBorder(Self.gold, lineWidth: 1) }
                        .offset(x: size * 0.12, y: -size * 0.08)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value.map { kind.showcaseTitle + ", " + $0 } ?? "")
            .accessibilityHidden(value == nil)
    }

    private func inscription(_ value: String) -> some View {
        ZStack {
            VStack(spacing: size * 0.025) {
                HStack(spacing: size * 0.03) {
                    hairline(from: .leading)
                    inscribedMark
                    hairline(from: .trailing)
                }
                Text(ATHLTHRecordInscription.text(value, size: size))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(maxWidth: size * 0.62)
                    .shadow(color: .black.opacity(0.6), radius: 0, y: size * 0.003)
            }
            .foregroundStyle(Self.gold)
            // The figures weigh more than the mark above them.
            .offset(y: -size * 0.01)
            ATHLTHArcText(text: kind.showcaseTitle.uppercased(), diameter: size)
                .foregroundStyle(Self.gold)
        }
    }

    private func hairline(from edge: UnitPoint) -> some View {
        LinearGradient(
            colors: [Color(red: 0.91, green: 0.74, blue: 0.44).opacity(0), Color(red: 0.91, green: 0.74, blue: 0.44)],
            startPoint: edge, endPoint: edge == .leading ? .trailing : .leading)
            .frame(width: size * 0.13, height: max(1, size * 0.004))
    }

    @ViewBuilder private var inscribedMark: some View {
        if let mark = kind.distanceMark {
            HStack(spacing: size * 0.02) {
                Image(systemName: "stopwatch.fill").font(.system(size: size * 0.055, weight: .semibold))
                Text(mark.number + " " + mark.unit).font(.system(size: size * 0.065, weight: .bold, design: .rounded))
            }
        } else if let lift = kind.lift {
            ATHLTHLiftFigure(lift: lift).frame(width: size * 0.17, height: size * 0.17)
        } else if kind == .strengthEstimatedOneRM {
            Text("1RM").font(.system(size: size * 0.075, weight: .bold, design: .rounded))
        } else {
            Image(systemName: kind.icon).font(.system(size: size * 0.08, weight: .semibold))
        }
    }

    @ViewBuilder private var content: some View {
        if let mark = kind.distanceMark {
            VStack(spacing: isLarge ? 0 : -size * 0.03) {
                if isLarge {
                    Image(systemName: "stopwatch.fill")
                        .font(.system(size: size * 0.075, weight: .semibold))
                }
                Text(mark.number)
                    .font(.system(size: numberSize(mark.number), weight: .bold, design: .rounded))
                Text(mark.unit)
                    .font(.system(size: size * (mark.unit.count > 2 ? 0.11 : 0.15), weight: .bold, design: .rounded))
            }
            .lineLimit(1)
        } else if let lift = kind.lift {
            ATHLTHLiftFigure(lift: lift)
                .frame(width: size * (isLarge ? 0.40 : 0.55), height: size * (isLarge ? 0.40 : 0.55))
        } else if kind == .strengthEstimatedOneRM {
            VStack(spacing: isLarge ? 0 : -size * 0.03) {
                Text("1").font(.system(size: numberSize("1"), weight: .bold, design: .rounded))
                Text("RM").font(.system(size: size * 0.15, weight: .bold, design: .rounded))
            }
        } else {
            Image(systemName: kind.icon).font(.system(size: size * (isLarge ? 0.27 : 0.38), weight: .semibold))
        }
    }

    private func numberSize(_ number: String) -> CGFloat {
        if isLarge { return size * (number.count > 2 ? 0.22 : 0.29) }
        return size * (number.count > 2 ? 0.28 : 0.38)
    }
}

/// One achievement in its own card, with sharing and swapping. The same card
/// opens from the profile and from the list of all achievements.
struct ATHLTHAwardSheet: View {
    enum Target: Identifiable, Hashable {
        case item(ATHLTHShowcaseItem)
        /// An empty place in the showcase.
        case add

        var id: String {
            switch self {
            case .item(let item): return item.id
            case .add: return "add"
            }
        }
    }

    private enum Step {
        case detail
        /// Choose what replaces the shown item.
        case swap
        /// Choose which place the shown item takes in a full showcase.
        case place
        case add
    }

    let stats: ProfilePerformanceStats?
    let healthRecords: [HealthPersonalRecord]
    let performanceWorkouts: [WorkoutSummary]

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var trophies: TrophyStore
    @EnvironmentObject private var profileRecords: ATHLTHProfileRecordSyncStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var item: ATHLTHShowcaseItem?
    @State private var step: Step
    @State private var values: [ProfileFeaturedRecordKind: String]
    @State private var share: ATHLTHSharePayload?
    @State private var detent: PresentationDetent
    @State private var changes = 0
    @State private var trail: ATHLTHRecordTrail?

    private static let compact = PresentationDetent.height(690)

    init(target: Target, knownValues: [ProfileFeaturedRecordKind: String], stats: ProfilePerformanceStats?,
         healthRecords: [HealthPersonalRecord], performanceWorkouts: [WorkoutSummary]) {
        self.stats = stats
        self.healthRecords = healthRecords
        self.performanceWorkouts = performanceWorkouts
        _values = State(initialValue: knownValues)
        switch target {
        case .item(let item):
            _item = State(initialValue: item)
            _step = State(initialValue: .detail)
            _detent = State(initialValue: Self.compact)
        case .add:
            _item = State(initialValue: nil)
            _step = State(initialValue: .add)
            _detent = State(initialValue: .large)
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var owner: UUID { session.profile.userID }
    private var canEdit: Bool {
        session.signedIn && profileRecords.ownsSelection(for: owner) && trophies.ownsShowcase(for: owner)
    }
    private var showcase: [ATHLTHShowcaseItem] {
        guard canEdit else { return [] }
        return profileRecords.showcaseSelection(legacyAwards: trophies.showcaseIDs)
    }
    private var isShown: Bool {
        guard let item else { return false }
        return showcase.contains(item)
    }

    var body: some View {
        NavigationStack {
            Group {
                if canEdit {
                    if step == .detail, let item {
                        detail(item)
                    } else {
                        choices
                    }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step != .detail, item != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Back", "Tilbake")) { show(.detail) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        .presentationDetents([Self.compact, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: changes)
        .sheet(item: $share) { payload in ATHLTHShareSheet(payload: payload) }
        .task(id: owner) { loadValues(); loadTrail() }
        .onChange(of: item) { _, _ in loadTrail() }
        .onChange(of: canEdit) { _, allowed in
            if !allowed { share = nil; dismiss() }
        }
    }

    private var navigationTitle: String {
        switch step {
        case .detail:
            // Also written along the edge of the piece, where it is small.
            if case .record(let kind)? = item { return kind.showcaseTitle }
            return tr("Achievement", "Utmerkelse")
        case .swap: return tr("Swap with", "Bytt til")
        case .place: return tr("Replace which?", "Hvilken skal ut?")
        case .add: return tr("Choose achievement", "Velg utmerkelse")
        }
    }

    // MARK: - The card

    private func detail(_ item: ATHLTHShowcaseItem) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                switch item {
                case .record(let kind):
                    ATHLTHRecordMark(kind: kind, size: 218, value: values[kind] ?? "—")
                        .shadow(color: .black.opacity(0.28), radius: 14, y: 9)
                        .padding(.bottom, 8)
                    if isAvailable(item) {
                        if let text = recordDetail(kind) { secondary(text) }
                        recordStory(kind)
                    } else {
                        secondary(tr("Not set yet. It appears here after a workout that records it.",
                                     "Ikke satt ennå. Den kommer her etter en økt som registrerer den."))
                    }
                case .award(let id):
                    if let trophy = trophies.trophies.first(where: { $0.id == id }) {
                        ATHLTHTrophyCoreView(trophy: trophy, size: 168)
                            .frame(minHeight: 174)
                            .padding(.bottom, 8)
                        Text(trophy.title)
                            .font(.system(size: 26, weight: .medium, design: .serif))
                        secondary(trophy.subtitle)
                        awardStory(trophy)
                    } else {
                        ContentUnavailableView(tr("Achievement not loaded", "Utmerkelse ikke lastet"), systemImage: "rosette")
                    }
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isAvailable(item) { actions(item) }
        }
    }

    private func secondary(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - The story behind it

    private func healthRecord(_ kind: ProfileFeaturedRecordKind) -> HealthPersonalRecord? {
        guard let healthKind = kind.healthKind else { return nil }
        return healthRecords.first { $0.kind == healthKind }
    }

    @ViewBuilder private func recordStory(_ kind: ProfileFeaturedRecordKind) -> some View {
        let record = healthRecord(kind)
        let facts = ATHLTHRecordFact.facts(
            date: record.map { tr("Set ", "Satt ") + dateText($0.date) } ?? trail?.dateText,
            improvement: record?.improvementText ?? trail?.improvementText,
            toBeat: kind.isRunningTotal ? nil : values[kind],
            lowerIsBetter: kind.lowerIsBetter,
            target: record?.nextTargetText ?? trail?.nextTargetText)
        if !facts.isEmpty {
            VStack(spacing: 0) {
                ForEach(facts) { fact in
                    if fact.id != facts.first?.id { Divider().padding(.leading, 30) }
                    factRow(fact)
                }
            }
            .padding(.vertical, -9)
            .storyCard()
        }
    }

    private func factRow(_ fact: ATHLTHRecordFact) -> some View {
        HStack(spacing: 10) {
            Image(systemName: fact.icon)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 20)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(fact.label).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(fact.value).fontWeight(.semibold).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(fact.label).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Text(fact.value).fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minHeight: 37)
        .accessibilityElement(children: .combine)
    }

    private func loadTrail() {
        trail = nil
        guard canEdit, strength.isLoaded(for: owner), case .record(let kind)? = item, healthRecord(kind) == nil else { return }
        trail = ATHLTHRecordTrail.make(for: kind, strength: strength.workoutHistory, workouts: performanceWorkouts)
    }

    private func awardStory(_ trophy: TrophyProgressItem) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            if let date = trophy.unlockedAt {
                storyRow("calendar", tr("Earned ", "Oppnådd ") + dateText(date))
            } else if !trophy.isUnlocked {
                storyRow("lock", tr("Not earned yet", "Ikke oppnådd ennå"))
            }
            if !trophy.isComplete {
                VStack(alignment: .leading, spacing: 7) {
                    if let next = trophy.nextStage {
                        storyRow("flag.checkered", tr("Next target: ", "Neste mål: ") + next.displayTarget)
                    }
                    ProgressView(value: trophy.progress).tint(ATHLTHTheme.premiumGold)
                    if let text = trophy.concreteProgressText {
                        Text(text).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
            NavigationLink { TrophyDetailView(trophyID: trophy.id) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle").frame(width: 20).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(tr("History and verification", "Historikk og bekreftelse"))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
        }
        .storyCard()
    }

    private func dateText(_ date: Date) -> String {
        let locale = Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_US")
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale))
    }

    private func storyRow(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func friendsStatus(_ item: ATHLTHShowcaseItem) -> some View {
        if isShown {
            ATHLTHShowcaseSharingRow(items: [item], bottomSpacing: 10)
        }
    }

    private func actions(_ item: ATHLTHShowcaseItem) -> some View {
        VStack(spacing: 0) {
            friendsStatus(item)
            buttons(item)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(ATHLTHPlanDesign.canvas)
    }

    private func buttons(_ item: ATHLTHShowcaseItem) -> some View {
        VStack(spacing: 10) {
            Button { openShare(item) } label: {
                Label(tr("Share", "Del"), systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.surface)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHPlanDesign.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .accessibilityIdentifier("athlth-award-share")

            // Side by side leaves room for the facts; very large text needs a row each.
            let pair = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            pair {
                Button {
                    if isShown {
                        show(.swap)
                    } else if showcase.count < ATHLTHShowcaseItem.limit {
                        save(ATHLTHShowcaseItem.toggled(item, in: showcase))
                    } else {
                        show(.place)
                    }
                } label: {
                    quietLabel(isShown ? tr("Swap for another", "Bytt mot en annen") : tr("Show on profile", "Vis på profilen"),
                               icon: isShown ? "arrow.left.arrow.right" : "plus")
                }
                .accessibilityIdentifier("athlth-award-swap")

                if isShown {
                    Button {
                        save(showcase.filter { $0 != item })
                        dismiss()
                    } label: {
                        quietLabel(tr("Remove from profile", "Fjern fra profilen"), icon: "minus")
                    }
                    .accessibilityIdentifier("athlth-award-remove")
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func quietLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).accessibilityHidden(true)
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
    }

    // MARK: - Choosing another

    private var recordChoices: [ProfileFeaturedRecordKind] {
        let shown = Set(showcase)
        return ProfileFeaturedRecordKind.allCases.filter { kind in
            isAvailable(.record(kind)) && !shown.contains(.record(kind))
        }
    }

    private var awardChoices: [TrophyProgressItem] {
        let shown = Set(showcase)
        return trophies.trophies.filter { trophy in
            trophy.isUnlocked && !trophy.isPrivateGoalAward && !shown.contains(.award(trophy.id))
        }
    }

    private var choices: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if step == .place {
                    ForEach(showcase) { choice in choiceRow(choice) }
                } else {
                    let records = recordChoices
                    let awards = awardChoices
                    if records.isEmpty && awards.isEmpty {
                        ContentUnavailableView(tr("No other achievements yet", "Ingen andre utmerkelser ennå"), systemImage: "rosette")
                    }
                    if !records.isEmpty {
                        groupTitle(tr("Records", "Rekorder"))
                        ForEach(records) { kind in choiceRow(.record(kind)) }
                    }
                    if !awards.isEmpty {
                        groupTitle(tr("Medals and trophies", "Medaljer og pokaler"))
                        ForEach(awards) { trophy in choiceRow(.award(trophy.id)) }
                    }
                }
            }
            .padding(16)
        }
    }

    private func groupTitle(_ text: String) -> some View {
        Text(text)
            .font(.athlthProfileCardTitle)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.top, 6)
    }

    private func choiceRow(_ choice: ATHLTHShowcaseItem) -> some View {
        Button { choose(choice) } label: {
            ATHLTHAwardRow(item: choice, value: value(of: choice), award: award(choice))
        }
        .buttonStyle(.plain)
    }

    private func choose(_ choice: ATHLTHShowcaseItem) {
        switch step {
        case .detail:
            return
        case .swap:
            guard let item else { return }
            save(ATHLTHShowcaseItem.replacing(item, with: choice, in: showcase))
            self.item = choice
            show(.detail)
        case .place:
            guard let item else { return }
            save(ATHLTHShowcaseItem.replacing(choice, with: item, in: showcase))
            show(.detail)
        case .add:
            save(ATHLTHShowcaseItem.toggled(choice, in: showcase))
            if ATHLTHShowcaseSharing.missing(for: [choice], privacy: social.privacy).isEmpty {
                dismiss()
            } else {
                // Stay open, so the question about friends is seen.
                item = choice
                show(.detail)
            }
        }
    }

    // MARK: - Data

    private func show(_ next: Step) {
        withAnimation(.snappy(duration: 0.25)) {
            step = next
            detent = next == .detail ? Self.compact : .large
        }
    }

    private func save(_ next: [ATHLTHShowcaseItem]) {
        guard canEdit, next != showcase else { return }
        profileRecords.setShowcase(next)
        trophies.setShowcaseAwards(next.compactMap { if case .award(let id) = $0 { return id }; return nil }, owner: owner)
        changes += 1
        // Friends see the new choice at once, not after the next refresh.
        if social.privacy?.userID == owner, social.privacy?.shareTrophyCabinet == true {
            let shown = trophies.showcaseTrophies
            Task { await social.syncOwnTrophies(shown) }
        }
    }

    private func award(_ id: String) -> TrophyProgressItem? {
        trophies.trophies.first { $0.id == id && $0.isUnlocked && !$0.isPrivateGoalAward }
    }

    private func award(_ item: ATHLTHShowcaseItem) -> TrophyProgressItem? {
        guard case .award(let id) = item else { return nil }
        return award(id)
    }

    private func value(of item: ATHLTHShowcaseItem) -> String? {
        guard case .record(let kind) = item else { return nil }
        return values[kind]
    }

    private func isAvailable(_ item: ATHLTHShowcaseItem) -> Bool {
        switch item {
        case .record(let kind):
            guard let value = values[kind] else { return false }
            return !value.isEmpty && value != "—" && value != "-"
        case .award(let id):
            return award(id) != nil
        }
    }

    private func recordDetail(_ kind: ProfileFeaturedRecordKind) -> String? {
        // The date has its own row, so only a pace is worth repeating here.
        if healthRecord(kind) != nil {
            guard kind.distanceMark != nil, kind != .fastest1K else { return nil }
            return kind.supportingDetail(healthRecords: healthRecords)
        }
        let text = profileRecords.detail(for: kind, local: kind.supportingDetail(healthRecords: healthRecords))
        return text.isEmpty || text == kind.shortTitle ? nil : text
    }

    private func openShare(_ item: ATHLTHShowcaseItem) {
        guard canEdit, isAvailable(item) else { return }
        switch item {
        case .record(let kind):
            guard let value = values[kind] else { return }
            share = .record(owner: owner, kind: kind, value: value, details: healthRecord(kind)?.improvementText ?? trail?.improvementText)
        case .award(let id):
            guard let trophy = award(id) else { return }
            share = .award(owner: owner, trophy: trophy)
        }
    }

    private func loadValues() {
        let userID = owner
        guard canEdit else { return }
        let ready = strength.isLoaded(for: userID)
        let records = ready ? strength.personalRecords : []
        let repRecords = ready ? strength.repPersonalRecords : []
        let history = ready ? strength.workoutHistory : []
        var updated: [ProfileFeaturedRecordKind: String] = [:]
        for kind in ProfileFeaturedRecordKind.allCases {
            let local = kind.displayValue(healthRecords: healthRecords, stats: stats,
                strengthRecords: records, strengthRepRecords: repRecords,
                performanceWorkouts: performanceWorkouts, strengthWorkouts: history)
            let value = profileRecords.value(for: kind, local: local)
            // Never replace a value the previous page already showed with nothing.
            updated[kind] = value == "—" ? (values[kind] ?? value) : value
        }
        values = updated
    }
}

private extension View {
    func storyCard() -> some View {
        self
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 10)
    }
}

struct ATHLTHAwardRow: View {
    let item: ATHLTHShowcaseItem
    let value: String?
    let award: TrophyProgressItem?

    var body: some View {
        HStack(spacing: 14) {
            switch item {
            case .record(let kind):
                ATHLTHRecordMark(kind: kind, size: 42).frame(width: 48)
                text(value ?? "—", kind.showcaseTitle)
            case .award:
                if let award {
                    ATHLTHTrophyCoreView(trophy: award, size: 42).frame(width: 48)
                    text(award.title, award.stageLabel)
                } else {
                    Image(systemName: "rosette").frame(width: 48)
                    text(ATHLTHLocalization.choose(english: "Achievement not loaded", norwegian: "Utmerkelse ikke lastet"), "")
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHidden(true)
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func text(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold)).monospacedDigit()
            if !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
    }
}

/// The showcase as a display case: the four chosen achievements on one shelf.
struct ATHLTHShowcaseDisplayCase: View {
    let items: [ATHLTHShowcaseItem]
    let recordValues: [ProfileFeaturedRecordKind: String]
    let awards: [TrophyProgressItem]
    let onSelect: (ATHLTHShowcaseItem?) -> Void

    private let gold = ATHLTHGearStage.gold

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(english: "Showcase", norwegian: "Utstilling"))
                    .font(.system(size: 24, weight: .medium, design: .serif))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Text("\(items.count)/\(ATHLTHShowcaseItem.limit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(gold)
            }
            Text(ATHLTHLocalization.choose(english: "Shown on your profile. Tap one to share or swap it.",
                                          norwegian: "Vises på profilen din. Trykk på en for å dele eller bytte."))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
            ATHLTHShowcaseShelf(items: items, recordValues: recordValues, awards: awards, onDark: true, onSelect: onSelect)
                .padding(.top, 22)
            Capsule()
                .fill(LinearGradient(colors: [gold.opacity(0.05), gold, gold.opacity(0.05)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1.5)
                .shadow(color: gold.opacity(0.55), radius: 7, y: 3)
                .padding(.top, 14)
                .accessibilityHidden(true)
        }
        .padding(18)
        .padding(.bottom, 4)
        .background {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            shape
                .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.24), Color(red: 0.05, green: 0.06, blue: 0.09)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    // Light from above, as in a display case.
                    shape.fill(RadialGradient(colors: [.white.opacity(0.13), .clear],
                                              center: .top, startRadius: 0, endRadius: 230))
                }
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [gold.opacity(0.65), .white.opacity(0.08)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 0.9)
                }
                .shadow(color: .black.opacity(0.14), radius: 18, y: 9)
        }
    }
}
