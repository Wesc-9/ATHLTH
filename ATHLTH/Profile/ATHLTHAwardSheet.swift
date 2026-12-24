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

struct ATHLTHRecordMark: View {
    let kind: ProfileFeaturedRecordKind
    var size: CGFloat = 44
    var onDark = false

    private var ink: Color { onDark ? .white : ATHLTHTheme.accent }
    private var tile: Color { onDark ? Color.white.opacity(0.10) : ATHLTHTheme.surfaceStone }

    var body: some View {
        content
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(tile, in: RoundedRectangle(cornerRadius: size * 0.31, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if kind.distanceMark != nil {
                    // The stopwatch marks a time, not a distance that was covered.
                    Image(systemName: "stopwatch.fill")
                        .font(.system(size: size * 0.23, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.premiumGold)
                        .frame(width: size * 0.41, height: size * 0.41)
                        .background(onDark ? Color(red: 0.12, green: 0.14, blue: 0.19) : ATHLTHTheme.card, in: Circle())
                        .offset(x: size * 0.14, y: -size * 0.12)
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if let mark = kind.distanceMark {
            VStack(spacing: -size * 0.03) {
                Text(mark.number)
                    .font(.system(size: size * (mark.number.count > 2 ? 0.34 : 0.45), weight: .bold, design: .rounded))
                Text(mark.unit)
                    .font(.system(size: size * (mark.unit.count > 2 ? 0.17 : 0.21), weight: .bold, design: .rounded))
            }
            .lineLimit(1)
        } else {
            Image(systemName: kind.icon).font(.system(size: size * 0.5, weight: .semibold))
        }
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
    @Environment(\.dismiss) private var dismiss
    @State private var item: ATHLTHShowcaseItem?
    @State private var step: Step
    @State private var values: [ProfileFeaturedRecordKind: String]
    @State private var share: ATHLTHSharePayload?
    @State private var detent: PresentationDetent
    @State private var changes = 0

    private static let compact = PresentationDetent.height(520)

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
        .task(id: owner) { loadValues() }
        .onChange(of: canEdit) { _, allowed in
            if !allowed { share = nil; dismiss() }
        }
    }

    private var navigationTitle: String {
        switch step {
        case .detail: return tr("Achievement", "Utmerkelse")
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
                    ATHLTHRecordMark(kind: kind, size: 92)
                        .padding(.bottom, 10)
                    Text(values[kind] ?? "—")
                        .font(.system(size: 42, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(kind.showcaseTitle).font(.athlthProfileCardTitle)
                    if let text = recordDetail(kind) { secondary(text) }
                case .award(let id):
                    if let trophy = award(id) {
                        ATHLTHTrophyCoreView(trophy: trophy, size: 112)
                            .frame(minHeight: 118)
                            .padding(.bottom, 6)
                        Text(trophy.title)
                            .font(.system(size: 26, weight: .medium, design: .serif))
                        secondary(trophy.subtitle)
                        if let date = trophy.unlockedAt {
                            secondary(date.formatted(date: .long, time: .omitted))
                        }
                    } else {
                        ContentUnavailableView(tr("Achievement not loaded", "Utmerkelse ikke lastet"), systemImage: "rosette")
                    }
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions(item) }
    }

    private func secondary(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func actions(_ item: ATHLTHShowcaseItem) -> some View {
        VStack(spacing: 10) {
            Button { openShare(item) } label: {
                Label(tr("Share", "Del"), systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.surface)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHPlanDesign.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .disabled(!isAvailable(item))
            .opacity(isAvailable(item) ? 1 : 0.4)
            .accessibilityIdentifier("athlth-award-share")

            Button {
                if isShown {
                    show(.swap)
                } else if showcase.count < ATHLTHShowcaseItem.limit {
                    save(ATHLTHShowcaseItem.toggled(item, in: showcase))
                } else {
                    show(.place)
                }
            } label: {
                Label(isShown ? tr("Swap for another", "Bytt mot en annen") : tr("Show on profile", "Vis på profilen"),
                      systemImage: isShown ? "arrow.left.arrow.right" : "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .accessibilityIdentifier("athlth-award-swap")

            if isShown {
                Button(tr("Remove from profile", "Fjern fra profilen")) {
                    save(showcase.filter { $0 != item })
                    dismiss()
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(minHeight: 32)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(ATHLTHPlanDesign.canvas)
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
            dismiss()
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
        let text = profileRecords.detail(for: kind, local: kind.supportingDetail(healthRecords: healthRecords))
        return text.isEmpty || text == kind.shortTitle ? nil : text
    }

    private func openShare(_ item: ATHLTHShowcaseItem) {
        guard canEdit, isAvailable(item) else { return }
        switch item {
        case .record(let kind):
            guard let value = values[kind] else { return }
            share = .record(owner: owner, kind: kind, value: value)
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

    private let gold = ATHLTHTheme.premiumGold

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
