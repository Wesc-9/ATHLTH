import AVKit
import Combine
import PhotosUI
import Supabase
import SwiftUI
import Translation
import UniformTypeIdentifiers
import UIKit

enum ExerciseLibrarySection: String, CaseIterable, Identifiable {
    case library
    case mine
    case marketplace

    var id: String { rawValue }

    // The segmented control exposes all three sections. An explicit mapping
    // keeps Marketplace reachable without tying its identity to array order.
    var segmentedIndex: Int {
        switch self {
        case .library: 0
        case .mine: 1
        case .marketplace: 2
        }
    }

    static func section(forSegmentedIndex index: Int) -> Self {
        switch index {
        case 1: .mine
        case 2: .marketplace
        default: .library
        }
    }

    var title: String {
        switch self {
        case .library:
            return ATHLTHLocalization.choose(
                english: "ATHLTH", norwegian: "ATHLTH"
            )
        case .mine:
            return ATHLTHLocalization.choose(
                english: "Mine", norwegian: "Mine"
            )
        case .marketplace:
            return ATHLTHLocalization.choose(
                english: "Marketplace", norwegian: "Marked"
            )
        }
    }
}

/// Alphabetical muscle order follows the app's language while "All"
/// stays pinned in front of the list.
enum ATHLTHExerciseMuscleFilterPresentation {
    static func sorted(
        _ parts: [String],
        title: (String) -> String
    ) -> [String] {
        parts.sorted {
            let comparison = title($0).localizedStandardCompare(title($1))
            return comparison == .orderedSame
                ? $0 < $1 : comparison == .orderedAscending
        }
    }

    /// All muscle surfaces use the same central icon map. No separate
    /// icon overrides in menus, chips or saved exercise previews.
    static func icon(for part: String) -> String {
        if let group = ExerciseMuscleGroup(rawValue: part) {
            return group.iconName
        }
        if part == "Legs" { return "figure.stairs" }
        return "figure.strengthtraining.traditional"
    }
}

/// Shared visual label for exercise and workout muscle filters.
struct ATHLTHExerciseMuscleFilterLabel: View {
    let title: String
    let value: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 6) {
            if value == "All" {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 12, weight: .medium))
            } else if let muscle = ExerciseMuscleGroup(rawValue: value) {
                ATHLTHMuscleGroupIcon(
                    group: muscle, size: ATHLTHLibraryFilterLayout.muscleIconSize,
                    tint: ATHLTHPlanDesign.accentInk
                )
                .frame(width: ATHLTHLibraryFilterLayout.muscleIconSize, height: ATHLTHLibraryFilterLayout.muscleIconSize)
                .accessibilityHidden(true)
            } else {
                Image(systemName:
                    ATHLTHExerciseMuscleFilterPresentation.icon(for: value)
                )
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(
                    ATHLTHPlanDesign.accentInk
                )
                .frame(width: ATHLTHLibraryFilterLayout.muscleIconSize, height: ATHLTHLibraryFilterLayout.muscleIconSize)
            }
            Text(title)
                .font(.caption.weight(selected ? .semibold : .medium))
        }
        .athlthLibraryFilterChrome(selected: selected)
    }
}

// Free strength starts a timing session, rather than describing an exercise.
// The normal catalog must never duplicate its single add-exercise shortcut.
enum ATHLTHFreeStrengthLibraryPresentation {
    static func showsShortcut(isSelectingExercise: Bool) -> Bool {
        isSelectingExercise
    }

    static func includesInExerciseResults(sourceIdentifier: String?) -> Bool {
        sourceIdentifier != "athlth-native-free-strength-training"
    }
}

// Scanning is a live-workout action, not a general library or planning card.
// Callers must opt in explicitly from an active strength training flow.
enum ATHLTHEquipmentScanVisibilityPolicy {
    static func showsEntryPoint(
        isLiveWorkoutPicker: Bool,
        isSelectingExercise: Bool,
        isLibraryTab: Bool
    ) -> Bool {
        isLiveWorkoutPicker && isSelectingExercise && isLibraryTab
    }
}

// Capture the equipment labels once per presentation, rather than
// rebuilding a native Menu while the athlete is scrolling it.
struct ATHLTHEquipmentFilterOption: Identifiable, Equatable {
    let id: String
    let title: String

    static func make(values: [String], title: (String) -> String) -> [Self] {
        Set(values).filter { $0 != "All" }.map {
            Self(id: $0, title: title($0))
        }.sorted { lhs, rhs in
            let order = lhs.title.localizedStandardCompare(rhs.title)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) ||
            id.localizedStandardContains(query)
    }
}

private struct ATHLTHEquipmentFilterPresentation: Identifiable {
    let id = UUID()
    let options: [ATHLTHEquipmentFilterOption]
}

// Resolve the button's bounds in the library's own overlay so the
// dropdown is never clipped by the horizontal filter ScrollView.
private struct ATHLTHEquipmentFilterAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

enum ATHLTHEquipmentDropdownLayout {
    static func frame(anchor: CGRect, container: CGSize) -> CGRect {
        let margin: CGFloat = 10
        let gap: CGFloat = 6
        let width = min(340, max(0, container.width - 2 * margin))
        let availableHeight = max(0, container.height - 2 * margin)
        let desired = min(420, availableHeight)
        let below = max(0, container.height - margin - anchor.maxY - gap)
        let above = max(0, anchor.minY - gap - margin)
        let opensBelow = below >= min(desired, 220) || below >= above
        let space = opensBelow ? below : above
        // With the keyboard or a small iPad window, use the available
        // library area if neither side can fit a usable dropdown.
        let height = min(desired, space >= 180 ? space : availableHeight)
        let x = min(max(margin, anchor.minX), max(margin, container.width - margin - width))
        let preferredY = opensBelow ? anchor.maxY + gap : anchor.minY - gap - height
        let y = min(max(margin, preferredY), max(margin, container.height - margin - height))
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

private struct ATHLTHEquipmentFilterDropdown: View {
    let options: [ATHLTHEquipmentFilterOption]
    let selected: String
    let onSelect: (String) -> Void
    let onClose: () -> Void
    @State private var query = ""

    var body: some View {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                TextField(ATHLTHLocalization.choose(
                    english: "Search equipment", norwegian: "Søk etter utstyr"),
                    text: $query)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityIdentifier("exercise-equipment-filter-search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Clear search", norwegian: "Tøm søk"))
                }
            }
            .padding(11)
            .background(ATHLTHTheme.cardWarm.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 12))
            .padding(10)

            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    if clean.isEmpty {
                        row(id: "All", title: ATHLTHLocalization.choose(
                            english: "All equipment", norwegian: "Alt utstyr"))
                    }
                    ForEach(clean.isEmpty ? options : options.filter { $0.matches(clean) }) { option in
                        row(id: option.id, title: option.title)
                    }
                    if !clean.isEmpty && !options.contains(where: { $0.matches(clean) }) {
                        Text(ATHLTHLocalization.choose(
                            english: "No matching equipment", norwegian: "Ingen utstyrstreff"))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("exercise-equipment-filter-list")
        }
        .background(Color.white, in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 14, x: 0, y: 6)
        .accessibilityAction(.escape, onClose)
    }

    private func row(id: String, title: String) -> some View {
        Button {
            onSelect(id)
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if selected == id {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .background(selected == id ? ATHLTHPlanDesign.selectedSurface : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == id ? [.isSelected] : [])
    }
}

/// Browsing activities are independent of the strength-only insertion API.
/// A parent selection and its dependent filters change together.
struct ATHLTHExerciseBrowseFilters: Equatable {
    var activity: ATHLTHExerciseBrowseActivity?
    var bodyPart = "All"
    var equipment = "All"
    var runningCategory: ATHLTHCompoundExercise.Category?
    var trainingUse: String? = nil

    func showsEquipmentFilter(isSelectingExercise: Bool) -> Bool {
        isSelectingExercise || activity == .strength
    }

    mutating func toggleActivity(_ value: ATHLTHExerciseBrowseActivity?) {
        let next = ATHLTHLibraryFilterLayout.toggled(activity, value, all: nil)
        self = Self(activity: next)
    }
}

enum ATHLTHExerciseBrowseActivity: String, CaseIterable, Identifiable {
    case strength, running, walking, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .strength: ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .running: ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå")
        case .other: ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        }
    }
    var symbol: String {
        switch self {
        case .strength: "dumbbell"
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .other: "figure.mixed.cardio"
        }
    }
    static func single(name: String, category: String?, bodyPart: String?) -> Self {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["running", "run", "jogging", "jogg", "løping", "løp", "treadmill",
            "treadmill running", "treadmill run", "running on a treadmill",
            "running (treadmill)", "løping på tredemølle", "løp på tredemølle", "løping på mølle", "løp på mølle", "tredemølle"].contains(title) { return .running }
        if ["walking", "walk", "gå", "gange", "walking on a treadmill",
            "treadmill walking", "gå på tredemølle", "gåing på tredemølle", "gange på tredemølle", "gå på mølle", "gåing", "gåing på mølle"].contains(title) { return .walking }
        if [category, bodyPart].compactMap({ $0?.lowercased() }).contains("cardio") { return .other }
        return .strength
    }

    /// Browse classification is deliberately independent of competition
    /// eligibility and recording. An exercise can belong to several filters.
    static func libraryActivities(name: String, category: String?, bodyPart: String?,
                                  sourceIdentifier: String?, uses: [String]) -> Set<Self> {
        let slug = sourceIdentifier ?? ""
        let categoryKey = (category ?? "").lowercased().replacingOccurrences(of: "_", with: " ")
        let primary = single(name: name, category: category, bodyPart: bodyPart)
        if [ATHLTHRunningLibraryExerciseAdapter.hillRunningSlug, ATHLTHRunningLibraryExerciseAdapter.stairRunningSlug].contains(slug) { return [.running] }
        if [ATHLTHRunningLibraryExerciseAdapter.hillWalkingSlug, ATHLTHRunningLibraryExerciseAdapter.stairWalkingSlug].contains(slug) { return [.walking] }
        if ATHLTHRunningLibraryExerciseAdapter.isInclineTreadmill(title: name, slug: sourceIdentifier) {
            return ATHLTHRunningLibraryExerciseAdapter.isWalkingTreadmill(name, slug: sourceIdentifier) ? [.walking] : [.running]
        }
        if primary == .running || primary == .walking { return [primary] }
        if ["treadmill-running", "athlth-native-treadmill-running", "treadmill-run"].contains(slug) { return [.running] }
        if ["incline-treadmill-walk", "treadmill-walking", "athlth-native-treadmill-walking"].contains(slug) ||
            ["incline treadmill walk", "gåing på tredemølle med stigning"].contains(name.lowercased()) {
            return [.walking]
        }
        let hybridStations: Set<String> = [
            "battle-ropes", "battle-rope-double-slam", "burpees", "mountain-climbers",
            "rowing-machine", "ski-erg", "athlth:rowing", "athlth:skierg",
            "sled-push", "sled-row", "athlth:sled-push", "athlth:sled-pull",
            "athlth-native-backward-sled-drag", "wall-ball", "athlth:wall-ball",
            "athlth:burpee-broad-jump", "athlth:sandbag-walking-lunge"
        ]
        if hybridStations.contains(slug) { return [.strength, .other] }
        if ["heel-flicks", "high-knees", "athlth-native-a-skip", "athlth-native-b-skip",
            "athlth-native-ankling", "athlth-native-wall-knee-drive",
            "athlth-native-straight-leg-bounds", "athlth-native-bounding",
            "athlth-native-pogo-jumps"].contains(slug) {
            return primary == .other ? [.running, .other] : [.running, .strength, .other]
        }
        if ["stretching", "stretch", "mobility", "yoga", "pilates", "recovery"].contains(categoryKey) {
            return uses.contains(where: { ["strength", "hypertrophy", "power"].contains($0) })
                ? [.strength, .other] : [.other]
        }
        if primary == .other { return [.other] }
        // Resistance, Olympic lifts and plyometrics belong to Strength.
        // Mobility, balance and conditioning are additional ways to find
        // the same exercise, not alternative copies of it.
        var activities: Set<Self> = [.strength]
        if uses.contains(where: { ["mobility", "balance", "coordination", "endurance"].contains($0) }) ||
            ["functional", "plyometric", "plyometrics"].contains(categoryKey) {
            activities.insert(.other)
        }
        return activities
    }

    @MainActor
    static func matchesLibraryFilter(_ filter: Self, entry: ExerciseLibraryEntry) -> Bool {
        libraryActivities(name: entry.name, category: entry.category, bodyPart: entry.bodyPart,
                          sourceIdentifier: entry.source == .custom ? nil : entry.sourceIdentifier,
                          uses: ExerciseLibraryStore.exerciseUseCases(entry)).contains(filter)
    }

    static func compound(_ item: ATHLTHCompoundExercise) -> Self {
        if let activity = item.studioMetadata?.activityCategory { return activity == .walking ? .walking : .running }
        let efforts = item.blocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }
        if !efforts.isEmpty && efforts.allSatisfy({ $0.cardioActivity?.rawValue == "walking" }) {
            return item.blocks.contains(where: { $0.kind == .exercise }) ? .other : .walking
        }
        if item.isRunning { return .running }
        if item.category == .strength { return .strength }
        return .other
    }
}

/// A presentation-only union. Compound recipes retain their original IDs,
/// blocks, ownership and detail destination; no synthetic strength exercise.
private enum ATHLTHExerciseBrowseRow: Identifiable {
    case single(ExerciseLibraryEntry, String)
    case compound(ATHLTHCompoundExercise)

    var id: String {
        switch self {
        case .single(let entry, _): entry.id.uuidString
        case .compound(let item): item.id
        }
    }
    var title: String {
        switch self {
        case .single(_, let title): title
        case .compound(let item): item.title
        }
    }
}

// Non-publishing memo: unrelated redraws must not scan the whole catalog.
@MainActor
private final class ATHLTHExercisePickerResultsCache {
    struct Key: Equatable {
        let filter: String
        let account: UUID
        let catalogRevision: Int
        let translationRevision: Int
        let norwegian: Bool
        let favoriteIDs: Set<String>
    }
    private var key: Key?
    private var entries: [ATHLTHExerciseBrowseRow] = []
    private var targets: [String: String] = [:]

    func resolve(
        _ key: Key, entries makeEntries: () -> [ATHLTHExerciseBrowseRow],
        targets makeTargets: ([ATHLTHExerciseBrowseRow]) -> [String: String]
    ) -> ([ATHLTHExerciseBrowseRow], [String: String]) {
        if self.key != key {
            entries = makeEntries()
            targets = makeTargets(entries)
            self.key = key
        }
        return (entries, targets)
    }
}

/// Lets another feature reuse the whole library, with its filters, search,
/// views and details, while it decides what may be added.
struct ATHLTHExercisePickerRules {
    /// Only these exercises are shown, each under the activity it counts as.
    let activities: [UUID: ATHLTHExerciseBrowseActivity]
    /// Changes whenever `activities` does, so cached results stay correct.
    let revision: String
    let selected: Set<UUID>
    var working: UUID? = nil
    let canAdd: (ExerciseLibraryEntry) -> Bool

    var offeredActivities: [ATHLTHExerciseBrowseActivity] {
        let used = Set(activities.values)
        return ATHLTHExerciseBrowseActivity.allCases.filter { used.contains($0) }
    }
}

struct ExerciseLibraryView: View {
    @EnvironmentObject private var social: SocialStore
    @State private var historyRefreshTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var subscriptionStore: SubscriptionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var recents: LibraryRecentsStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject private var norwegianTranslations = NorwegianExerciseAutoTranslation.shared
    @State private var nameTranslationConfig: TranslationSession.Configuration?
    @State private var languageStatus: LanguageAvailability.Status = .unsupported

    let source: ExerciseLibrarySection?
    let selectionTitle: String?
    let selectionActionTitle: String?
    let selectionEnabled: Bool
    let selectedExerciseCounts: [UUID: Int]
    let onSelect: ((ExerciseLibraryEntry) -> Void)?
    let onSelectCompound: (([WorkoutTemplateBlock]) -> Void)?
    let insertionPhase: WorkoutPhaseKind
    private var unifiedPicker: Bool { onSelectCompound != nil }
    private var isWorkoutPicker: Bool { onSelect != nil || unifiedPicker }
    let pickerRules: ATHLTHExercisePickerRules?
    /// Browsing starts with the training form; a plain strength picker does not.
    private var filtersByActivity: Bool { onSelect == nil || unifiedPicker || pickerRules != nil }

    private func canSelect(_ entry: ExerciseLibraryEntry) -> Bool {
        selectionEnabled && (pickerRules?.canAdd(entry) ?? true)
    }

    private func isChosen(_ entry: ExerciseLibraryEntry) -> Bool {
        pickerRules?.selected.contains(entry.id) == true
    }

    private func addLabel(_ entry: ExerciseLibraryEntry) -> String {
        let name = library.libraryRowName(entry)
        if pickerRules != nil {
            return isChosen(entry)
                ? name + ", " + ATHLTHLocalization.choose(english: "already added", norwegian: "allerede lagt til")
                : ATHLTHLocalization.choose(english: "Add ", norwegian: "Legg til ") + name
        }
        return ATHLTHLocalization.choose(english: "Add " + name + " to workout", norwegian: "Legg til " + name + " i økten")
    }
    private var singleSelection: ((ExerciseLibraryEntry) -> Void)? {
        if let onSelect { return onSelect }
        guard let onSelectCompound else { return nil }
        return { entry in
            onSelectCompound([ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: insertionPhase)])
        }
    }
    let allowsEquipmentScan: Bool
    // Optional Studio presentation hook; the existing picker and phone
    // continue to use the normal detail navigation.
    let onInspect: ((ExerciseLibraryEntry) -> Void)?

    @State private var query = ""
    @State private var queryInput = ""
    @State private var browseFilters = ATHLTHExerciseBrowseFilters()
    private var selectedBodyPart: String {
        get { browseFilters.bodyPart }
        nonmutating set { browseFilters.bodyPart = newValue }
    }
    private var browseActivity: ATHLTHExerciseBrowseActivity? {
        get { browseFilters.activity }
        nonmutating set { browseFilters.activity = newValue }
    }
    private var runningCategory: ATHLTHCompoundExercise.Category? {
        get { browseFilters.runningCategory }
        nonmutating set { browseFilters.runningCategory = newValue }
    }
    @State private var compoundRecords: [ATHLTHCompoundExercise] = []
    @State private var compoundRevision = 0
    @State private var savedMainSectionIDs: Set<UUID> = []
    @ObservedObject private var workoutCatalog = WorkoutTemplateCatalogStore.shared
    private var selectedEquipment: String {
        get { browseFilters.equipment }
        nonmutating set { browseFilters.equipment = newValue }
    }
    @State private var equipmentFilterPresentation: ATHLTHEquipmentFilterPresentation?
    @State private var resultsCache = ATHLTHExercisePickerResultsCache()
    @State private var standaloneFavorites = false
    @State private var visibleLimit = ATHLTHLibraryPagination.pageSize
    @Environment(\.displayScale) private var libraryDisplayScale
    @State private var artworkPrefetch: Task<Void, Never>?
    @State private var pendingProjectionRefresh: Task<Void, Never>?
    @State private var pendingHistoryRefresh = false

    // A tapped letter changes the 50-row window, not the number of mounted rows.
    @State private var visibleStartIndex = 0
    @State private var alphabetJumpRevision = 0
    @State private var lastOpenedExerciseID: String?
    @State private var pendingReturnExerciseID: String?
    @State private var scrollExerciseID: String?
    @State private var searchExpanded = false
    @State private var displayMode: ATHLTHLibraryDisplayMode = .list
    @State private var preferredColumns = 0
    @State private var libraryViewWidth: CGFloat = 390
    @State private var showingCreateExercise = false
    @State private var showingEquipmentCamera = false
    @State private var showingCameraUnavailable = false
    @State private var showingEquipmentSubscription = false
    @State private var equipmentPhoto: UIImage?
    @State private var scannerIsAnalyzing = false
    @State private var scannerAnalysis: ATHLTHEquipmentScanResponse?
    @State private var scannerMessage: String?
    @State private var scannerResultsActive = false
    @State private var scannerCandidates: [ExerciseLibraryEntry] = []
    @State private var scannerTask: Task<Void, Never>?
    @State private var scanIdentity = UUID()
    @State private var selectedSection: ExerciseLibrarySection = .library
    @State private var strengthHistoryIndex =
        ATHLTHLibraryWorkoutHistory.StrengthExerciseIndex.empty

    private func refreshExerciseHistory() {
        guard !isWorkoutPicker, displayMode == .list, selectedSection != .marketplace else { return }
        let owner = session.profile.userID
        historyRefreshTask?.cancel()
        historyRefreshTask = Task { @MainActor in
            let index = await Task.detached(priority: .utility) {
                let history = AccountLocalStorage.read(
                    [StrengthWorkoutLog].self, name: "strengthHistory", userID: owner
                ) ?? []
                return ATHLTHLibraryWorkoutHistory.strengthExerciseIndex(workouts: history)
            }.value
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            if strengthHistoryIndex != index { strengthHistoryIndex = index }
        }
    }

    init(
        source: ExerciseLibrarySection? = nil,
        initialBodyPart: String = "All",
        initialQuery: String = "",
        initialActivity: ATHLTHExerciseBrowseActivity? = nil,
        insertionPhase: WorkoutPhaseKind = .main,
        onSelectCompound: (([WorkoutTemplateBlock]) -> Void)? = nil,
        selectionTitle: String? = nil,
        selectedExerciseCounts: [UUID: Int] = [:],
        selectionActionTitle: String? = nil,
        selectionEnabled: Bool = true,
        allowsEquipmentScan: Bool = false,
        pickerRules: ATHLTHExercisePickerRules? = nil,
        onInspect: ((ExerciseLibraryEntry) -> Void)? = nil,
        onSelect: ((ExerciseLibraryEntry) -> Void)? = nil
    ) {
        self.source = source
        _query = State(initialValue: initialQuery)
        _queryInput = State(initialValue: initialQuery)
        _searchExpanded = State(initialValue: !initialQuery.isEmpty)
        _selectedSection = State(initialValue: source ?? .library)
        self.selectionTitle = selectionTitle
        self.selectionActionTitle = selectionActionTitle
        self.selectionEnabled = selectionEnabled
        self.selectedExerciseCounts = selectedExerciseCounts
        self.onSelect = onSelect
        self.onSelectCompound = onSelectCompound
        self.insertionPhase = insertionPhase
        self.allowsEquipmentScan = allowsEquipmentScan
        self.pickerRules = pickerRules
        self.onInspect = onInspect
        // Callers may still pass legacy detailed muscle names. Keep the
        // picker aligned with the nine visible familiar groups.
        let normalizedBodyPart =
            ExerciseLibraryStore.canonicalMuscleFilter(initialBodyPart)
        let bodyPart = ExerciseLibraryStore.commonMuscleFilters.contains(normalizedBodyPart)
            ? normalizedBodyPart : "All"
        _browseFilters = State(initialValue: ATHLTHExerciseBrowseFilters(
            activity: initialActivity ?? (onSelect == nil && bodyPart != "All" ? .strength : nil),
            bodyPart: bodyPart
        ))
    }

    private var results: [ExerciseLibraryEntry] {
        // Marketplace retains its remote catalog; all three local source tabs
        // share the same filters and result cards.
        if selectedSection == .marketplace {
            return []
        }
        if (onSelect == nil || unifiedPicker) && browseActivity == .running && runningCategory != nil { return [] }
        return library.search(
            query: query,
            bodyPart: selectedBodyPart,
            equipment: selectedEquipment
        )
        .filter { entry in
            guard !social.isMarketplaceCreatorBlocked(entry.exercise.originalCreatorID ?? entry.exercise.ownerID) else { return false }
            let sourceMatches: Bool
            if (onSelect == nil || unifiedPicker) && standaloneFavorites {
                sourceMatches = favorites.isFavorite(.exercise, itemID: entry.id.uuidString)
            } else {
            switch selectedSection {
            case .library:
                // Unified library: ATHLTH, RepDB and owned exercises share
                // the same catalog. Mine is an optional filter below.
                sourceMatches = (onSelect != nil && !unifiedPicker) || entry.source != .custom
            case .mine:
                sourceMatches = entry.source == .custom
            case .marketplace:
                sourceMatches = false
            }
            }

            // Free strength is a workout-start option, not a standalone
            // exercise for browsing, favoriting or opening in the library.
            // Keep it selectable only from an add-exercise flow.
            let isExercise = ATHLTHFreeStrengthLibraryPresentation
                .includesInExerciseResults(
                    sourceIdentifier: entry.sourceIdentifier
                )
            if let pickerRules {
                guard let activity = pickerRules.activities[entry.id],
                      browseActivity == nil || browseActivity == activity else { return false }
                return isExercise && (browseFilters.trainingUse.map {
                    ExerciseLibraryStore.exerciseUseCases(entry).contains($0)
                } ?? true)
            }
            let activityMatches = (onSelect != nil && !unifiedPicker) || (browseActivity.map {
                ATHLTHExerciseBrowseActivity.matchesLibraryFilter($0, entry: entry)
            } ?? true)
            let useMatches = browseFilters.trainingUse.map { ExerciseLibraryStore.exerciseUseCases(entry).contains($0) } ?? true
            return sourceMatches && isExercise && activityMatches && useMatches
        }
    }

    /// Background notifications may arrive during a gesture. Coalesce them
    /// into one current-account projection pass after a bounded quiet wait.
    /// Explicit refresh, account changes and initial appearance remain immediate.
    private func scheduleProjectionRefresh(includeHistory: Bool = false) {
        pendingHistoryRefresh = pendingHistoryRefresh || includeHistory
        guard pendingProjectionRefresh == nil else { return }
        let owner = session.profile.userID
        pendingProjectionRefresh = Task { @MainActor in
            _ = await ATHLTHOptionalScrollWork.waitForQuiet()
            guard !Task.isCancelled, owner == session.profile.userID else { return }
            if pendingHistoryRefresh { refreshExerciseHistory() }
            refreshCompoundRecords()
            pendingHistoryRefresh = false
            pendingProjectionRefresh = nil
        }
    }

    private func cancelProjectionRefresh() {
        pendingProjectionRefresh?.cancel()
        pendingProjectionRefresh = nil
        pendingHistoryRefresh = false
    }

    private func refreshCompoundRecords() {
        guard onSelect == nil || unifiedPicker, browseActivity != .strength else { return }
        let saved = ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: session.profile.userID)
        let savedIDs = Set(saved.map(\.id))
        if savedMainSectionIDs != savedIDs { savedMainSectionIDs = savedIDs }
        let updated = ATHLTHCompoundExerciseCatalog.build(
            running: RunningWorkoutLibraryStore.builtInTemplates, workoutCatalog: workoutCatalog.entries, saved: saved)
            .filter { $0.category != .strength }
        // A return from a detail screen must not invalidate the browse window
        // when the underlying catalog has not changed.
        let unchanged = updated.count == compoundRecords.count &&
            zip(updated, compoundRecords).allSatisfy { pair in
                pair.0.id == pair.1.id && pair.0.title == pair.1.title &&
                pair.0.category == pair.1.category && pair.0.sourceIDs == pair.1.sourceIDs &&
                pair.0.isPersonal == pair.1.isPersonal && pair.0.familyID == pair.1.familyID &&
                pair.0.protocolID == pair.1.protocolID && pair.0.blocks == pair.1.blocks
            }
        guard !unchanged else { return }
        compoundRecords = updated
        compoundRevision += 1
    }

    private func browseRows() -> [ATHLTHExerciseBrowseRow] {
        let single = displayedResults.map { ATHLTHExerciseBrowseRow.single($0, library.localizedExerciseName($0)) }
        guard (onSelect == nil || unifiedPicker), !scannerResultsActive, selectedSection != .marketplace,
              browseActivity != .strength, selectedBodyPart == "All", selectedEquipment == "All", browseFilters.trainingUse == nil else { return single }
        let clean = ATHLTHWorkoutLibraryExerciseIndex.normalize(query)
        let blockedWorkouts = Set(session.savedWorkoutTemplates.filter { social.isMarketplaceCreatorBlocked($0.sharedSourceOwnerID) }.map(\.id))
        let compound = compoundRecords.filter { item in
            guard blockedWorkouts.isDisjoint(with: item.sourceIDs) else { return false }
            let activity = ATHLTHExerciseBrowseActivity.compound(item)
            let sourceMatches = standaloneFavorites
                ? favorites.isFavorite(.exercise, itemID: item.id)
                : (selectedSection == .mine ? item.isPersonal : !item.isPersonal)
            return sourceMatches &&
                (browseActivity == nil || activity == browseActivity) &&
                (runningCategory == nil || item.category == runningCategory) &&
                (clean.isEmpty || [item.title, item.category.title, item.detail, activity.title]
                    .contains { ATHLTHWorkoutLibraryExerciseIndex.normalize($0).contains(clean) })
        }.map { ATHLTHExerciseBrowseRow.compound($0) }
        guard !compound.isEmpty else { return single }
        return ATHLTHLibraryAlphabetSort.sorted(single + compound, title: { $0.title })
    }

    private func compoundCard(_ item: ATHLTHCompoundExercise) -> some View {
        let activity = ATHLTHExerciseBrowseActivity.compound(item)
        return VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                ATHLTHCompoundExerciseDetailView(exercise: item, insertionPhase: insertionPhase, onSelect: onSelectCompound, selectionDisabled: !selectionEnabled)
                    .onAppear { lastOpenedExerciseID = item.id }
            } label: {
                if displayMode == .grid {
                    VStack(alignment: .leading, spacing: 7) {
                        ATHLTHCompoundArtwork(blocks: item.blocks, symbol: activity.symbol,
                            size: onSelectCompound == nil ? 64 : 72, singlePreview: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 3)
                        Text(ATHLTHLibraryName.exerciseCard(item.title, grid: true))
                            .font(onSelectCompound == nil ? .subheadline.weight(.semibold) : .system(size: 12.5, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.87)
                            .accessibilityLabel(item.title)
                            .multilineTextAlignment(.leading)
                        Text(item.category.title)
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                        Text(item.detail)
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.libraryDifficultyTitle)
                            .font(.caption2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: onSelectCompound == nil ? 137 : 157, alignment: .topLeading)
                } else {
                    HStack(spacing: 13) {
                        ATHLTHCompoundArtwork(blocks: item.blocks, symbol: activity.symbol,
                            size: isWorkoutPicker ? 48 : 68, singlePreview: true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ATHLTHLibraryName.exerciseCard(item.title, grid: false))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .accessibilityLabel(item.title)
                            Text(activity.title + " · " + item.category.title)
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(item.detail)
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(item.libraryDifficultyTitle)
                                .font(.caption2).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        if !isWorkoutPicker {
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        } else {
                            Color.clear.frame(width: 70, height: 1)
                        }
                    }
                    .athlthExerciseLibraryRowChrome(isWorkoutPicker: isWorkoutPicker)
                }
            }
            .buttonStyle(.plain)
            if displayMode == .grid, let onSelectCompound {
                Divider()
                    .padding(.top, 6)
                compoundQuickAddButton(item, onSelect: onSelectCompound, grid: true)
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(displayMode == .grid ? 12 : 0)
        .background {
            if displayMode == .grid {
                RoundedRectangle(cornerRadius: 20).fill(ATHLTHTheme.card)
            }
        }
        .overlay {
            if displayMode == .grid {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onSelectCompound {
                if displayMode != .grid {
                    compoundQuickAddButton(item, onSelect: onSelectCompound, grid: false)
                        .padding(8)
                }
            } else {
                LibraryFavoriteButton(kind: .exercise, itemID: item.id,
                    title: item.title, subtitle: item.category.title + " · " + item.detail,
                    icon: activity.symbol)
                    .padding(8)
            }
        }
        .contextMenu {
            if item.isPersonal && item.sourceIDs.contains(where: savedMainSectionIDs.contains) {
                Button(role: .destructive) {
                    for id in item.sourceIDs where savedMainSectionIDs.contains(id) {
                        ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(id, userID: session.profile.userID)
                    }
                    refreshCompoundRecords()
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Remove saved main section", norwegian: "Fjern lagret hoveddel"), systemImage: "trash")
                }
            }
        }
        .accessibilityIdentifier("compound-exercise-" + item.id)
    }

    private func compoundQuickAddButton(
        _ item: ATHLTHCompoundExercise,
        onSelect: @escaping ([WorkoutTemplateBlock]) -> Void,
        grid: Bool
    ) -> some View {
        Button {
            onSelect(item.blocksForReuse(in: insertionPhase))
        } label: {
            if grid {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 17, weight: .medium))
                    Text(ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"))
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
            } else {
                VStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .bold))
                    Text(ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"))
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 62, height: 53)
                .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(ATHLTHTheme.accent.opacity(0.20), lineWidth: 0.8)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!selectionEnabled)
        .opacity(selectionEnabled ? 1 : 0.4)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Add " + item.title + " to workout",
            norwegian: "Legg til " + item.title + " i økten"
        ))
        .accessibilityIdentifier("compound-exercise-add-" + item.id)
    }

    private var freeStrengthShortcutLabel: some View {
        HStack(spacing: 13) {
            Image(systemName: "stopwatch")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(
                    ATHLTHPlanDesign.ink,
                    in: RoundedRectangle(cornerRadius: 13)
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(ATHLTHLocalization.choose(
                    english: "Free strength training",
                    norwegian: "Fri styrketrening"
                ))
                .font(.subheadline.weight(.semibold))
                Text(ATHLTHLocalization.choose(
                    english: "Start a workout timer without selecting individual exercises",
                    norwegian: "Registrer aktivitetstid uten å legge inn øvelser én og én"
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "plus.circle")
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(13)
        .background(.white, in: RoundedRectangle(cornerRadius: 17))
        .overlay(
            RoundedRectangle(cornerRadius: 17)
                .stroke(ATHLTHPlanDesign.outline, lineWidth: 1)
        )
    }

    // Search now returns an alphabetized cached result. Avoid repeating
    // an expensive localized name sort on every SwiftUI state publication.
    private var displayedResults: [ExerciseLibraryEntry] {
        if scannerResultsActive {
            guard let scannerAnalysis else { return [] }
            let regularIDs = Set(results.map(\.id))
            return library.alphabetized(
                scannerAnalysis.matchedExercises(in: scannerCandidates)
                    .filter { regularIDs.contains($0.id) }
            )
        }
        return results
    }

    private var selectedSectionIndex:
        Binding<Int> {
        Binding(
            get: {
                selectedSection.segmentedIndex
            },
            set: { index in
                selectedSection = ExerciseLibrarySection.section(
                    forSegmentedIndex: index
                )
            }
        )
    }

    private var standaloneScope: Binding<ATHLTHUnifiedLibraryScope> {
        Binding(
            get: {
                if standaloneFavorites { return .favorites }
                return selectedSection == .mine ? .mine : .athlth
            },
            set: { scope in
                standaloneFavorites = scope == .favorites
                selectedSection = scope == .mine ? .mine : .library
                artworkPrefetch?.cancel()
                visibleStartIndex = 0
                visibleLimit = ATHLTHLibraryPagination.pageSize
            }
        )
    }

    private var pageFilterKey: String {
        [query, selectedBodyPart, selectedEquipment, selectedSection.rawValue,
         String(standaloneFavorites), String(scannerResultsActive), browseActivity?.rawValue ?? "all",
         runningCategory?.rawValue ?? "all", browseFilters.trainingUse ?? "all", pickerRules?.revision ?? "",
         social.marketplaceBlockedCreatorIDs.map(\.uuidString).sorted().joined(separator: ",")].joined(separator: "|")
    }

    var body: some View {
        // Reuse one filtered/sorted list for empty state, rows and alphabet targets.
        // Marketplace has its own remote catalog. Do not filter/sort the
        // entire on-device exercise library while that tab is selected.
        let presentation: ([ATHLTHExerciseBrowseRow], [String: String])
        if selectedSection == .marketplace {
            presentation = ([], [:])
        } else if scannerResultsActive {
            let scanned = browseRows()
            presentation = (scanned, ATHLTHLibraryAlphabetLookup(items: scanned, id: { $0.id }, title: { $0.title }).targets)
        } else {
            presentation = resultsCache.resolve(
                .init(filter: pageFilterKey + "|" + String(compoundRevision), account: session.profile.userID,
                      catalogRevision: library.catalogRevision,
                      translationRevision: norwegianTranslations.revision,
                      norwegian: ATHLTHLocalization.isNorwegian,
                      favoriteIDs: standaloneFavorites ? Set(favorites.favorites.filter { $0.itemType == .exercise }.map(\.itemID)) : []),
                entries: { browseRows() },
                targets: { ATHLTHLibraryAlphabetLookup(items: $0, id: { $0.id }, title: { $0.title }).targets }
            )
        }
        let (entries, alphabetTargets) = presentation
        return VStack(spacing: 0) {
            if onSelect == nil || unifiedPicker {
                HStack(spacing: 10) {
                    if selectedSection == .marketplace {
                        Button {
                            selectedSection = .library
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Back to exercises",
                                    norwegian: "Tilbake til øvelser"
                                ),
                                systemImage: "chevron.left"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.plain)
                    } else {
                        ATHLTHLibrarySourcePicker(selection: standaloneScope)
                            .accessibilityIdentifier("exercises-source-filter")
                    }
                    if source == nil && !unifiedPicker {
                        Button {
                            selectedSection = selectedSection == .marketplace
                                ? .library : .marketplace
                        } label: {
                            Image(systemName: selectedSection == .marketplace
                                  ? "books.vertical" : "bag")
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .frame(width: 44, height: 44)
                                .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Exercise marketplace", norwegian: "Øvelsesmarked"
                        ))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            } else if source == nil {
                ATHLTHLibraryGlossyTabRow(
                    titles: ExerciseLibrarySection.allCases.map(\.title),
                    selection: selectedSectionIndex,
                    identifiers: ExerciseLibrarySection.allCases.map {
                        "exercise-library-source-\($0.rawValue)"
                    }
                )
                .padding(.horizontal)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }

            if selectedSection == .marketplace {
                ATHLTHExerciseMarketplaceView()
            } else {
            HStack(spacing: 5) {
                Menu {
                    Button(ATHLTHLocalization.choose(english: "All uses", norwegian: "Alle bruksområder")) {
                        browseFilters.trainingUse = nil
                    }
                    ForEach(["strength", "hypertrophy", "power", "running", "balance", "coordination", "stability", "mobility", "endurance", "eccentric", "foot", "core"], id: \.self) { use in
                        Button {
                            browseFilters.trainingUse = browseFilters.trainingUse == use ? nil : use
                        } label: {
                            if browseFilters.trainingUse == use {
                                Label(ExerciseLibraryStore.localizedExerciseUseCase(use), systemImage: "checkmark")
                            } else {
                                Text(ExerciseLibraryStore.localizedExerciseUseCase(use))
                            }
                        }
                    }
                } label: {
                    filterChip(browseFilters.trainingUse.map(ExerciseLibraryStore.localizedExerciseUseCase) ?? ATHLTHLocalization.choose(english: "Goal", norwegian: "Mål"), active: browseFilters.trainingUse != nil)
                        .lineLimit(1).minimumScaleFactor(0.78)
                }
                .accessibilityIdentifier("exercise-training-use-filter")
                if browseFilters.showsEquipmentFilter(isSelectingExercise: isWorkoutPicker && !unifiedPicker) {
                    equipmentFilterButton
                }
                Spacer(minLength: 0)
                Button { searchExpanded.toggle() } label: {
                    Image(systemName: "magnifyingglass")
                        .frame(width: 44, height: 44)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Search exercises", norwegian: "Søk i øvelser"
                ))
                ATHLTHLibraryDisplayPicker(
                    selection: $displayMode,
                    columns: $preferredColumns
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 7)

            filters
            translationAvailabilityBanner

            if selectedSection == .library, !unifiedPicker, pickerRules == nil,
               ATHLTHFreeStrengthLibraryPresentation.showsShortcut(
                   isSelectingExercise: onSelect != nil
               ),
               let onSelect,
               let free = library.athlthCatalogExercises.first(where: {
                   $0.sourceIdentifier == "athlth-native-free-strength-training"
               }) {
                // The shortcut only appears inside the exercise picker.
                // It is intentionally absent from the standalone library.
                Button {
                    onSelect(free)
                } label: {
                    freeStrengthShortcutLabel
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }


            if ATHLTHEquipmentScanVisibilityPolicy.showsEntryPoint(
                isLiveWorkoutPicker: allowsEquipmentScan,
                isSelectingExercise: onSelect != nil,
                isLibraryTab: selectedSection == .library
            ) {
                Button {
                    beginEquipmentScan()
                } label: {
                    HStack(spacing: 11) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.accent)
                        .frame(width: 38, height: 38)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(
                            english: "Scan gym equipment",
                            norwegian: "Skann treningsapparat"
                        ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(
                            session.hasPaidAccess
                            ? ATHLTHLocalization.choose(
                                english: "Camera opens directly · the photo is analyzed on your phone",
                                norwegian: "Kamera åpnes direkte · bildet analyseres på telefonen"
                            )
                            : ATHLTHLocalization.choose(
                                english: "ATHLTH+ · Unlock equipment recognition",
                                norwegian: "ATHLTH+ · Lås opp apparatgjenkjenning"
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer()
                    Image(systemName:
                        session.hasPaidAccess ? "arrow.up.right" : "lock.fill"
                    )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accent)
                }
                .padding(12)
                .background(
                    Color.white,
                    in: RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius)
                        .stroke(ATHLTHPlanDesign.outline, lineWidth: 1)
                }
            }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.bottom, 5)
            }

            if scannerResultsActive {
                equipmentScanFilterSummary
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            if scannerIsAnalyzing {
                ProgressView(ATHLTHLocalization.choose(
                    english: "Analyzing equipment and finding exercises…",
                    norwegian: "Analyserer apparatet og finner aktuelle øvelser…"
                ))
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if selectedSection == .library &&
                library.isLoading &&
                library.athlthCatalogExercises.isEmpty && entries.isEmpty {
                ProgressView(ATHLTHLocalization.choose(
                    english: "Loading exercises…", norwegian: "Laster øvelser…"
                ))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                if scannerResultsActive {
                    scannerEmptyState
                } else if selectedSection == .mine && query.isEmpty {
                    ContentUnavailableView {
                        Label(ATHLTHLocalization.choose(
                            english: "No personal exercises yet",
                            norwegian: "Ingen egne øvelser ennå"
                        ), systemImage: "dumbbell")
                    } description: {
                        Text(ATHLTHLocalization.choose(
                            english: "Create an exercise or explicitly save a main exercise to see it here.",
                            norwegian: "Lag en egen øvelse eller velg å lagre en hovedøvelse for å se den her."
                        ))
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 34, weight: .ultraLight))
                            .foregroundStyle(ATHLTHPlanDesign.accent)
                            .frame(width: 72, height: 72)
                            .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                        Text(ATHLTHLocalization.choose(
                            english: "No matching exercises",
                            norwegian: "Ingen øvelser funnet"
                        ))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(library.errorMessage ?? ATHLTHLocalization.choose(
                            english: "Try a different search or adjust the filters.",
                            norwegian: "Prøv et annet søk eller juster filtrene."
                        ))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .multilineTextAlignment(.center)
                        if selectedBodyPart != "All" || selectedEquipment != "All" ||
                       !query.isEmpty || browseActivity != nil {
                            Button(ATHLTHLocalization.choose(
                                english: "Clear filters", norwegian: "Nullstill filtrene"
                            )) {
                                clearBrowseFilters()
                                query = ""
                                queryInput = ""
                            }
                            .font(.subheadline.weight(.semibold))
                            .tint(ATHLTHPlanDesign.accent)
                            .padding(.top, 4)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(
                            columns: ATHLTHLibraryResponsiveLayout.columns(
                                mode: displayMode,
                                width: libraryViewWidth,
                                reservedHorizontalSpace: ATHLTHLibraryAlphabetLayout.reservedHorizontalSpace,
                                accessibilityText: dynamicTypeSize.isAccessibilitySize,
                                preferredColumns: preferredColumns
                            ),
                            spacing: 10
                        ) {
                            ForEach(
                                ATHLTHLibraryAlphabetWindow.visible(
                                    entries, start: visibleStartIndex, limit: visibleLimit
                                )
                            ) { row in
                                Group {
                                    switch row {
                                    case .compound(let item):
                                        compoundCard(item)
                                    case .single(let entry, _):
                                    if displayMode == .grid, let onSelect = singleSelection {
                                        // A dedicated footer keeps the entire
                                        // illustration and title unobstructed
                                        // in a three-column workout picker.
                                        selectableExerciseGridCard(
                                            entry,
                                            onSelect: onSelect
                                        )
                                    } else {
                                        ZStack(
                                            alignment:
                                                .topTrailing
                                        ) {
                                            exerciseBrowseLink(entry)

                                            if let onSelect = singleSelection {
                                                Button {
                                                    recordExerciseSelection(entry)
                                                    onSelect(entry)
                                                } label: {
                                                    VStack(spacing: 3) {
                                                        if pickerRules?.working == entry.id {
                                                            ProgressView().controlSize(.small)
                                                        } else {
                                                            Image(systemName: isChosen(entry) ? "checkmark" : "plus")
                                                                .font(.system(size: 18, weight: .bold))
                                                            Text(isChosen(entry)
                                                                ? ATHLTHLocalization.choose(english: "Added", norwegian: "Lagt til")
                                                                : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"))
                                                            .font(.system(size: 10, weight: .semibold))
                                                        }
                                                    }
                                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                                    .frame(width: 62, height: 53)
                                                    .background(
                                                        Color.white.opacity(0.90),
                                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    )
                                                    .overlay {
                                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                            .stroke(ATHLTHTheme.accent.opacity(0.20), lineWidth: 0.8)
                                                    }
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(!canSelect(entry))
                                                .opacity(canSelect(entry) || isChosen(entry) || pickerRules?.working == entry.id ? 1 : 0.4)
                                                .accessibilityLabel(addLabel(entry))
                                                .padding(8)
                                            } else if !isWorkoutPicker {
                                                LibraryFavoriteButton(
                                                    kind: .exercise,
                                                    itemID: entry.id.uuidString,
                                                    title: library.libraryRowName(entry),
                                                    subtitle: [
                                                        entry.shownBodyPart.map(library.localizedBodyPartTitle),
                                                        (entry.isOpenStrength ? nil : ExerciseLibraryStore.browseEquipment(entry).first.map(library.localizedEquipmentTitle))
                                                    ]
                                                    .compactMap { $0 }
                                                    .joined(separator: " · "),
                                                    icon: "dumbbell.fill"
                                                )
                                                .padding(8)
                                            }
                                        }
                                    }
                                    }
                                }
                                .id(row.id)
                                .onAppear {
                                    // Ignore callbacks from an older page or filter.
                                    let end = min(entries.count, visibleStartIndex + visibleLimit)
                                    let threshold = max(visibleStartIndex, end - 12)
                                    guard threshold >= 0, threshold < end, end < entries.count,
                                          entries[threshold..<end].contains(where: { $0.id == row.id })
                                    else { return }
                                    visibleLimit += ATHLTHLibraryPagination.pageSize
                                    guard !isWorkoutPicker else { return }
                                    // Warm only a small local lookahead, never download
                                    // private or remote media speculatively.
                                    artworkPrefetch?.cancel()
                                    let urls = entries[end..<min(entries.count, end + 6)].compactMap { candidate -> URL? in
                                        guard case .single(let entry, _) = candidate,
                                              let url = entry.imageStartURL, url.isFileURL,
                                              url.path.hasPrefix(Bundle.main.bundleURL.path + "/")
                                        else { return nil }
                                        return url
                                    }
                                    let pixels = ATHLTHExerciseThumbnailSizing.pixels(points: 68, scale: libraryDisplayScale)
                                    artworkPrefetch = Task(priority: .background) {
                                        // Visible thumbnails are unaffected; only speculative lookahead waits.
                                        guard await ATHLTHOptionalScrollWork.waitForQuiet() else { return }
                                        for url in urls {
                                            guard !Task.isCancelled, await ATHLTHOptionalScrollWork.waitForQuiet() else { return }
                                            _ = await ATHLTHLocalExerciseThumbnailLoader.shared.thumbnail(for: url, maxPixels: pixels)
                                            await Task.yield()
                                        }
                                    }
                                }
                            }

                            if selectedSection == .library,
                               let attributionURL =
                                    URL(
                                        string:
                                            "https://repdb.co"
                                    ) {
                                Link(
                                    destination:
                                        attributionURL
                                ) {
                                    HStack(
                                        spacing: 5
                                    ) {
                                        Text(
                                            "Exercise data by RepDB"
                                        )
                                        Image(
                                            systemName:
                                                "arrow.up.right"
                                        )
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                                }
                                .padding(.top, 8)
                                .padding(
                                    .bottom,
                                    4
                                )
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.leading, ATHLTHLibraryAlphabetLayout.leading)
                        .padding(.trailing, ATHLTHLibraryAlphabetLayout.trailing)
                        .padding(.vertical, 16)
                        ATHLTHLibraryLoadMoreButton(
                            shown: min(
                                ATHLTHExerciseAlphabetPage.remainingCount(
                                    total: entries.count,
                                    startIndex: visibleStartIndex
                                ),
                                visibleLimit
                            ),
                            total: ATHLTHExerciseAlphabetPage.remainingCount(
                                total: entries.count,
                                startIndex: visibleStartIndex
                            )
                        ) {
                            visibleLimit += ATHLTHLibraryPagination.pageSize
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                    }
                    // Even a mounted lazy-grid target can refuse scrollTo.
                    // Rebuild at the tapped letter every time, including A.
                    .id(alphabetJumpRevision)
                    .scrollPosition(id: $scrollExerciseID, anchor: .top)
                    .task(id: pendingReturnExerciseID) {
                        guard let id = pendingReturnExerciseID else { return }
                        guard let index = entries.firstIndex(where: { $0.id == id }) else {
                            pendingReturnExerciseID = nil
                            return
                        }
                        // If a catalog update moved the exercise beyond the
                        // mounted page, extend or rebuild the window first.
                        if index < visibleStartIndex {
                            visibleStartIndex = max(0, index - 12)
                            visibleLimit = ATHLTHLibraryPagination.pageSize
                        } else if index >= visibleStartIndex + visibleLimit {
                            visibleLimit = index - visibleStartIndex + ATHLTHLibraryPagination.pageSize
                        }
                        await Task.yield()
                        guard !Task.isCancelled, pendingReturnExerciseID == id else { return }
                        scrollExerciseID = id
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            proxy.scrollTo(id, anchor: .top)
                        }
                        pendingReturnExerciseID = nil
                    }
                    .accessibilityIdentifier("athlth-exercise-library-scroll")
                    .athlthScrollPhaseProbe(.library)
                    // Refresh only the exercise results. Source tabs and
                    // display/filter controls remain outside this scroll view
                    // and do not slide down with the refresh indicator.
                    .refreshable {
                        async let exercises: Void = library.refresh(force: true)
                        async let saved: Void = favorites.refresh()
                        _ = await (exercises, saved)
                        if onSelect == nil || unifiedPicker { await workoutCatalog.refresh(); refreshCompoundRecords() }
                    }
                    .overlay(
                        alignment: .trailing
                    ) {
                        if !entries.isEmpty {
                            ATHLTHExerciseAlphabetIndex(
                                // Targets must cover ALL matching exercises, not
                                // only the 50 rows currently mounted in the grid.
                                targets: alphabetTargets,
                                onJump: { id in
                                    guard let index = entries.firstIndex(where: { $0.id == id })
                                    else { return }
                                    artworkPrefetch?.cancel()
                                    lastOpenedExerciseID = nil
                                    pendingReturnExerciseID = nil
                                    scrollExerciseID = id
                                    visibleStartIndex = index
                                    visibleLimit = ATHLTHLibraryPagination.pageSize
                                    alphabetJumpRevision += 1
                                }
                            )
                            .padding(.trailing, ATHLTHLibraryAlphabetLayout.indexInset)
                        }
                    }
                }
            }
        }
        }
        .background(
            ATHLTHPremiumCanvas(
                accent:
                    ATHLTHTheme.accent
            )
        )
        .overlayPreferenceValue(ATHLTHEquipmentFilterAnchor.self) { anchor in
            if let anchor, let presentation = equipmentFilterPresentation {
                GeometryReader { geometry in
                    let frame = ATHLTHEquipmentDropdownLayout.frame(
                        anchor: geometry[anchor], container: geometry.size)
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { equipmentFilterPresentation = nil }
                            .accessibilityHidden(true)

                        ATHLTHEquipmentFilterDropdown(
                            options: presentation.options,
                            selected: selectedEquipment,
                            onSelect: { value in
                                selectedEquipment = value
                                equipmentFilterPresentation = nil
                            },
                            onClose: { equipmentFilterPresentation = nil }
                        )
                        .id(presentation.id)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                    }
                }
                // Do not animate changes to the frame or lazy row identities
                // when live exercise metrics or the keyboard update.
                .transaction { $0.animation = nil }
            }
        }
        .navigationTitle(selectionTitle ?? ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isWorkoutPicker || unifiedPicker {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingCreateExercise = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Create exercise", norwegian: "Opprett øvelse"
                    ))
                    .accessibilityIdentifier("exercise-library-create-button")
                }
            }
        }
        .sheet(isPresented: $showingCreateExercise.keepingPresentedWhenInactive(scenePhase)) {
            CustomExerciseEditorView(onSavedCompound: {
                refreshCompoundRecords()
                selectedSection = .mine
                standaloneFavorites = false
                clearBrowseFilters()
                query = ""
                queryInput = ""
            }, onSaved: { _ in
                selectedSection = .mine
                standaloneFavorites = false
                clearBrowseFilters()
                query = ""
                queryInput = ""
            })
                .environmentObject(library)
                .environmentObject(session)
        }
        .sheet(isPresented: $showingEquipmentSubscription.keepingPresentedWhenInactive(scenePhase)) {
            SubscriptionOfferView {
                session.applyStoreKitEntitlement(
                    subscriptionStore.activeEntitlement
                )
                showingEquipmentSubscription = false
            }
        }
        .fullScreenCover(isPresented: $showingEquipmentCamera.keepingPresentedWhenInactive(scenePhase)) {
            ATHLTHEquipmentCameraPicker(
                onCapture: { captured in
                    showingEquipmentCamera = false
                    processEquipmentPhoto(captured)
                },
                onCancel: {
                    showingEquipmentCamera = false
                }
            )
            .ignoresSafeArea()
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Camera not available",
                norwegian: "Kamera ikke tilgjengelig"
            ),
            isPresented: $showingCameraUnavailable
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "A camera is required to scan gym equipment.",
                norwegian: "Du trenger et kamera for å skanne treningsapparater."
            ))
        }
        .onChange(of: pageFilterKey) { _, _ in
            // Do not remount the results scroll view for each search letter.
            // The alphabet index alone triggers an intentional scroll reset.
            lastOpenedExerciseID = nil
            pendingReturnExerciseID = nil
            scrollExerciseID = nil
            artworkPrefetch?.cancel()
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onDisappear {
            artworkPrefetch?.cancel()
            cancelProjectionRefresh()
        }
        .onChange(of: selectedSection) { _, section in
            equipmentFilterPresentation = nil
            if section == .mine, scannerResultsActive {
                resetEquipmentScan()
            }
        }
        .onAppear {
            if compoundRecords.isEmpty { refreshCompoundRecords() }
            if let id = lastOpenedExerciseID {
                pendingReturnExerciseID = id
                lastOpenedExerciseID = nil
            }
            displayMode = .load(userID: session.profile.userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(
                userID: session.profile.userID
            )
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            libraryViewWidth = width
        }
        .onChange(of: workoutCatalog.entries) { _, _ in scheduleProjectionRefresh() }
        .onChange(of: browseActivity) { _, activity in
            if activity != .strength { scheduleProjectionRefresh() }
        }
        .onChange(of: session.profile.userID) { _, userID in
            lastOpenedExerciseID = nil
            pendingReturnExerciseID = nil
            scrollExerciseID = nil
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
            cancelProjectionRefresh()
            historyRefreshTask?.cancel()
            compoundRecords = []
            refreshCompoundRecords()
            strengthHistoryIndex = .empty
            equipmentFilterPresentation = nil
            displayMode = .load(userID: userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: userID)
        }
        .task(id: "\(session.profile.userID)|\(displayMode == .list && selectedSection != .marketplace)") {
            refreshExerciseHistory()
        }
        .onChange(of: displayMode) { _, mode in
            mode.save(userID: session.profile.userID)
        }
        .onChange(of: preferredColumns) { _, count in
            ATHLTHLibraryColumnPreference.save(
                count, userID: session.profile.userID
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)
            .compactMap { $0.object as? UUID }
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
        ) { owner in
            guard owner == session.profile.userID else { return }
            scheduleProjectionRefresh(includeHistory: true)
        }
        // Debounce typing so long catalog scans do not run for each key.
        .task(id: queryInput) {
            do {
                try await Task.sleep(for: .milliseconds(180))
            } catch { return }
            guard !Task.isCancelled else { return }
            let normalized = queryInput.trimmingCharacters(in: .whitespacesAndNewlines)
            // Ignore whitespace-only edits and avoid triggering a full
            // catalog search when the effective query has not changed.
            if query != normalized { query = normalized }
        }
        .task {
            if isWorkoutPicker {
                guard await ATHLTHOptionalScrollWork.waitForQuiet(), !Task.isCancelled else { return }
                if library.repDBExercises.isEmpty { await library.refresh() }
                if unifiedPicker, workoutCatalog.entries.isEmpty { await workoutCatalog.refresh() }
            } else {
                await workoutCatalog.refresh()
                recents.refresh()
                async let exerciseRefresh: Void = library.refresh()
                async let favoriteRefresh: Void = favorites.refresh()
                _ = await (exerciseRefresh, favoriteRefresh)
            }
        }
        .task(id: standaloneFavorites) {
            if isWorkoutPicker && standaloneFavorites { await favorites.refresh() }
        }
        .task {
            guard !isWorkoutPicker, ATHLTHLocalization.isNorwegian else { return }
            languageStatus = await NorwegianExerciseAutoTranslation.availabilityStatus()
            if languageStatus == .installed {
                nameTranslationConfig = NorwegianExerciseAutoTranslation.configuration()
            }
        }
        .translationTask(nameTranslationConfig) { session in
            guard !isWorkoutPicker else { return }
            let pendingNames = library.selectableExercises
                .filter { $0.source == .repDB }
                .filter {
                    NorwegianExerciseText.name(for: $0.sourceIdentifier) == nil
                      && ATHLTHExerciseNameLocalization.norwegianName(for: $0.name)
                         == $0.name
                }
                .map(\.name)
            await norwegianTranslations.translate(texts: pendingNames, using: session)
        }
    }

    /// Keep the scan photo and feedback within the exercise picker, not
    /// another NavigationStack or a second exercise list.
    private var equipmentScanFilterSummary: some View {
        HStack(spacing: 11) {
            if let equipmentPhoto {
                Image(uiImage: equipmentPhoto)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Scanned equipment",
                        norwegian: "Skannet treningsapparat"
                    ))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(scannerAnalysis?.equipmentName ??
                    ATHLTHLocalization.choose(
                        english: scannerMessage == nil
                            ? "Analyzing equipment" : "Analysis failed",
                        norwegian: scannerMessage == nil
                            ? "Analyserer apparatet" : "Analyse mislyktes"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)

                Text(scannerIsAnalyzing
                    ? ATHLTHLocalization.choose(
                        english: "Filtering the ATHLTH exercise library…",
                        norwegian: "Filtrerer ATHLTH-biblioteket…"
                    )
                    : (scannerMessage ??
                        ATHLTHLocalization.choose(
                            english: "\(displayedResults.count) relevant exercises · verify equipment",
                            norwegian: "\(displayedResults.count) aktuelle øvelser · kontroller apparatet"
                        )))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button {
                beginEquipmentScan()
            } label: {
                Image(systemName: "camera.fill")
                    .font(.subheadline)
                    .frame(width: 36, height: 36)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Scan again",
                norwegian: "Skann på nytt"
            ))

            Button {
                resetEquipmentScan()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 32, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Clear equipment filter",
                norwegian: "Fjern apparatfilter"
            ))
        }
        .padding(12)
        .background(
            ATHLTHPlanDesign.selectedSurface.opacity(0.70),
            in: RoundedRectangle(cornerRadius: 17, style: .continuous)
        )
    }

    private var scannerEmptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 30))
                .foregroundStyle(ATHLTHPlanDesign.accent)

            Text(scannerMessage == nil
                ? ATHLTHLocalization.choose(
                    english: "No matching exercises",
                    norwegian: "Ingen aktuelle øvelser funnet"
                )
                : ATHLTHLocalization.choose(
                    english: "Could not analyze the photo",
                    norwegian: "Kunne ikke analysere bildet"
                )
            )
            .font(.headline)

            Text(scannerMessage ?? (
                scannerAnalysis?.confidence == "low"
                    ? ATHLTHLocalization.choose(
                        english: "The photo was too uncertain. Try a clearer picture of the entire machine.",
                        norwegian: "Apparatet ble ikke gjenkjent sikkert. Prøv et tydeligere bilde av hele apparatet."
                    )
                    : ATHLTHLocalization.choose(
                        english: "No exercises matched this machine and the active filters.",
                        norwegian: "Ingen øvelser passer til apparatet og filtrene som er valgt."
                    )
            ))
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .multilineTextAlignment(.center)

            if scannerMessage != nil,
               let equipmentPhoto {
                Button {
                    processEquipmentPhoto(equipmentPhoto)
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Try again with the same photo",
                            norwegian: "Prøv igjen med samme bilde"
                        ),
                        systemImage: "arrow.clockwise"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHPlanDesign.ink)
            }

            Button(ATHLTHLocalization.choose(
                english: "Show all exercises",
                norwegian: "Vis alle øvelser"
            )) {
                resetEquipmentScan()
            }
            .buttonStyle(.bordered)
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func beginEquipmentScan() {
        guard session.hasPaidAccess else {
            showingEquipmentSubscription = true
            return
        }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            showingCameraUnavailable = true
            return
        }
        showingEquipmentCamera = true
    }

    /// Capturing a photo is an explicit scan action. The entry point explains
    /// that AI analyzes the photo before the user opens the camera.
    private func processEquipmentPhoto(_ image: UIImage) {
        guard session.hasPaidAccess else {
            resetEquipmentScan()
            showingEquipmentSubscription = true
            return
        }
        scannerTask?.cancel()
        let identity = UUID()
        scanIdentity = identity
        equipmentPhoto = image
        scannerAnalysis = nil
        scannerMessage = nil
        scannerIsAnalyzing = true
        scannerResultsActive = true

        // Prevent older search filters from silently hiding matched exercises.
        query = ""
        queryInput = ""
        selectedBodyPart = "All"
        selectedEquipment = "All"
        selectedSection = .library

        let candidates = ATHLTHEquipmentScanCandidateSelector.select(
            from: library.search(query: "")
        )
        scannerCandidates = candidates

        scannerTask = Task {
            do {
                let options = Array(Set(candidates.flatMap { $0.exercise.equipment })).sorted()
                let equipment = try await ATHLTHEquipmentVisionService()
                    .analyze(image: image, options: options)
                let matches = equipment.map {
                    ATHLTHLocalEquipmentRecognition.matching(equipment: $0, entries: candidates)
                } ?? []
                let analysis = ATHLTHEquipmentScanResponse(
                    equipmentName: equipment ?? ATHLTHLocalization.choose(english: "Unknown equipment", norwegian: "Ukjent utstyr"),
                    confidence: equipment == nil ? "low" : "medium",
                    explanation: "",
                    exerciseIDs: matches.map { $0.id.uuidString }
                )
                guard !Task.isCancelled, scanIdentity == identity else {
                    return
                }
                scannerAnalysis = analysis
                scannerIsAnalyzing = false
            } catch {
                guard !Task.isCancelled, scanIdentity == identity else {
                    return
                }
                // Keep the service's safe, localized failure reason
                // instead of disguising every provider error as a bad photo.
                scannerMessage = ATHLTHEquipmentScannerError.from(error)
                    .localizedDescription
                scannerIsAnalyzing = false
            }
        }
    }

    private func resetEquipmentScan() {
        scannerTask?.cancel()
        scannerTask = nil
        scanIdentity = UUID()
        scannerIsAnalyzing = false
        scannerResultsActive = false
        scannerAnalysis = nil
        scannerMessage = nil
        scannerCandidates = []
        equipmentPhoto = nil
    }

    @ViewBuilder
    private var translationAvailabilityBanner: some View {
        if !isWorkoutPicker && ATHLTHLocalization.isNorwegian &&
           selectedSection == .library &&
           languageStatus == .supported {
            Button {
                // The system explicitly asks before downloading any missing
                // language model. Nothing is bundled inside ATHLTH itself.
                nameTranslationConfig = NorwegianExerciseAutoTranslation.configuration()
                languageStatus = .installed
            } label: {
                Label(
                    "Oversett resten av øvelsesnavnene til norsk",
                    systemImage: "character.book.closed"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 17)
        }
    }

    private var filters: some View {
        VStack(spacing: 10) {
            if searchExpanded || !queryInput.isEmpty {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField(
                    ATHLTHLocalization.choose(
                        english: "Search exercise, muscle or equipment",
                        norwegian: "Søk øvelse på norsk eller engelsk"
                    ),
                    text: $queryInput
                )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if !queryInput.isEmpty {
                    Button {
                        query = ""
                        queryInput = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(11)
            .background(
                LinearGradient(
                    colors: [
                        ATHLTHTheme.card,
                        ATHLTHTheme.cardWarm
                            .opacity(0.58)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
                .stroke(
                    Color.white.opacity(0.72),
                    lineWidth: 0.8
                )
            }
            .shadow(
                color:
                    ATHLTHTheme.accentDeep
                        .opacity(0.055),
                radius: 10,
                x: 0,
                y: 5
            )

            }

            // Keep the selected parent outside the scrolling child rail.
            // Resetting it must never depend on the child's scroll position.
            HStack(spacing: 8) {
                if filtersByActivity, let activity = browseActivity {
                    activityChip(activity)
                        .fixedSize(horizontal: true, vertical: false)
                }
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            if filtersByActivity && browseActivity == nil {
                                activityChip(nil).id("activity-all")
                                ForEach(pickerRules?.offeredActivities ?? ATHLTHExerciseBrowseActivity.allCases) { activity in
                                    activityChip(activity).id("activity-" + activity.rawValue)
                                }
                            }
                        if !filtersByActivity || browseActivity == .strength {
                            if onSelect != nil {
                                muscleGroupChip(ATHLTHLocalization.choose(english: "All", norwegian: "Alle"), value: "All").id("All")
                            }
                            ForEach(ATHLTHExerciseMuscleFilterPresentation.sorted(
                                library.bodyParts, title: library.localizedBodyPartTitle
                            ), id: \.self) { part in
                                muscleGroupChip(library.localizedBodyPartTitle(part), value: part).id(part)
                            }
                        } else if browseActivity == .running, pickerRules == nil {
                            ForEach([ATHLTHCompoundExercise.Category.intervals, .threshold, .hills, .fartlek, .running]) { category in
                                Button {
                                    runningCategory = runningCategory == category ? nil : category
                                } label: {
                                    Text(category.title)
                                        .athlthLibraryFilterChrome(selected: runningCategory == category)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("exercise-running-category-" + category.rawValue)
                                .accessibilityAddTraits(runningCategory == category ? [.isSelected] : [])
                                .id("running-" + category.rawValue)
                            }
                        }
                        }
                        .padding(.vertical, 2)
                        .padding(.trailing, 16)
                    }
                    .id(browseActivity?.rawValue ?? "all-activities")
                    .onAppear {
                        if onSelect != nil {
                            proxy.scrollTo(selectedBodyPart, anchor: .center)
                        }
                    }
                    .onChange(of: selectedBodyPart) { _, value in
                        // The picker can center its selected muscle. Browsing
                        // must not move or hide the pinned activity button.
                        if onSelect != nil {
                            proxy.scrollTo(value, anchor: .center)
                        }
                    }
                }
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 62 : 48)
            .padding(.trailing, -16)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Activity and exercise filters", norwegian: "Treningsform og øvelsesfiltre"
            ))

        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var equipmentFilterButton: some View {
        Button {
            equipmentFilterPresentation = ATHLTHEquipmentFilterPresentation(
                options: ATHLTHEquipmentFilterOption.make(
                    values: library.browseEquipmentOptions,
                    title: library.localizedEquipmentTitle))
        } label: {
            filterChip(selectedEquipment == "All"
                ? ATHLTHLocalization.choose(english: "Equipment", norwegian: "Utstyr")
                : library.localizedEquipmentTitle(selectedEquipment),
                active: selectedEquipment != "All")
                .lineLimit(1).minimumScaleFactor(0.78)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("exercise-equipment-filter")
        .anchorPreference(key: ATHLTHEquipmentFilterAnchor.self, value: .bounds) { $0 }
    }

    private func clearBrowseFilters() {
        browseFilters = ATHLTHExerciseBrowseFilters()
        equipmentFilterPresentation = nil
    }

    private func activityChip(_ activity: ATHLTHExerciseBrowseActivity?) -> some View {
        let selected = browseActivity == activity
        return Button {
            browseFilters.toggleActivity(activity)
            equipmentFilterPresentation = nil
        } label: {
            HStack(spacing: 6) {
                Image(systemName: activity?.symbol ?? "square.grid.2x2")
                Text(activity?.title ?? ATHLTHLocalization.choose(english: "All", norwegian: "Alle"))
                if selected && activity != nil {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .athlthLibraryFilterChrome(selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityHint(selected && activity != nil
            ? ATHLTHLocalization.choose(english: "Clear activity and related filters", norwegian: "Fjern treningsform og tilhørende filtre")
            : "")
        .accessibilityIdentifier("exercise-activity-" + (activity?.rawValue ?? "all"))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func muscleGroupChip(_ title: String, value: String) -> some View {
        let selected = selectedBodyPart == value
        return Button {
            selectedBodyPart = selected ? "All" : value
        } label: {
            ATHLTHExerciseMuscleFilterLabel(title: title, value: value, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func filterChip(_ text: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text(text)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .athlthLibraryFilterChrome(selected: active)
    }

    @ViewBuilder
    private func exerciseBrowseLink(_ entry: ExerciseLibraryEntry) -> some View {
        if ATHLTHDeviceRole.isIPad && session.signedIn && !isWorkoutPicker {
            exerciseBrowseNavigation(entry)
                .draggable(ATHLTHStudioDragPayload.exercise(entry.id).encoded)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Drag to a workout editor to add a copy.",
                    norwegian: "Dra til en øktbygger for å legge til en kopi."
                ))
        } else {
            exerciseBrowseNavigation(entry)
        }
    }

    @ViewBuilder
    private func exerciseBrowseNavigation(_ entry: ExerciseLibraryEntry) -> some View {
        if let onInspect, !isWorkoutPicker {
            Button {
                recordExerciseSelection(entry)
                onInspect(entry)
            } label: { exerciseBrowseLabel(entry) }
                .buttonStyle(.plain)
        } else {
            NavigationLink {
                ExerciseDetailView(entry: entry, selectionTitle: selectionActionTitle ?? selectionTitle, onSelect: singleSelection, selectionDisabled: !canSelect(entry))
                    .onAppear { lastOpenedExerciseID = entry.id.uuidString }
            } label: { exerciseBrowseLabel(entry) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { recordExerciseSelection(entry) })
        }
    }

    @ViewBuilder
    private func exerciseBrowseLabel(_ entry: ExerciseLibraryEntry) -> some View {
        if displayMode == .grid { exerciseGridCard(entry) }
        else { exerciseRow(entry) }
    }

    private func recordExerciseSelection(_ entry: ExerciseLibraryEntry) {
        recents.markUsed(
            .exercise,
            itemID: entry.id.uuidString,
            title: library.libraryRowName(entry),
            subtitle: [
                entry.shownBodyPart.map(library.localizedBodyPartTitle),
                (entry.isOpenStrength ? nil : ExerciseLibraryStore.browseEquipment(entry).first.map(library.localizedEquipmentTitle))
            ]
                .compactMap { $0 }
                .joined(separator: " · "),
            icon: "dumbbell.fill"
        )
    }

    /// Image-first compact card; list and grid open the same detail and
    /// preserve the existing favorites/add controls on each exercise.
    /// Dedicated grid tile for selection mode. The image, exercise name and
    /// action each have their own space, rather than overlaying the image
    /// with a large button on narrow three-column grids.
    private func selectableExerciseGridCard(
        _ entry: ExerciseLibraryEntry,
        onSelect: @escaping (ExerciseLibraryEntry) -> Void
    ) -> some View {
        VStack(spacing: 0) {
            NavigationLink {
                ExerciseDetailView(
                    entry: entry,
                    selectionTitle: selectionActionTitle ?? selectionTitle,
                    onSelect: onSelect,
                    selectionDisabled: !canSelect(entry)
                )
                .onAppear { lastOpenedExerciseID = entry.id.uuidString }
            } label: {
                exerciseGridContent(entry, compact: true)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 157,
                        alignment: .topLeading
                    )
                    .overlay(alignment: .topTrailing) {
                        if let count = selectedExerciseCounts[entry.id], count > 0 {
                            Label("\(count)", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(ATHLTHTheme.accentDeep, in: Capsule())
                                .accessibilityLabel(ATHLTHLocalization.choose(
                                    english: "In workout: \(count)", norwegian: "I økten: \(count)"))
                        }
                    }
                    .padding(11)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                TapGesture().onEnded {
                    recordExerciseSelection(entry)
                }
            )
            .accessibilityHint(
                ATHLTHLocalization.choose(
                    english: "Open exercise details",
                    norwegian: "Åpne øvelsesdetaljer"
                )
            )

            Rectangle()
                .fill(ATHLTHPlanDesign.outline.opacity(0.7))
                .frame(height: 0.7)

            Button {
                recordExerciseSelection(entry)
                onSelect(entry)
            } label: {
                HStack(spacing: 6) {
                    if pickerRules?.working == entry.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: isChosen(entry) ? "checkmark.circle.fill" : "plus.circle.fill")
                            .font(.system(size: 17, weight: .medium))
                        Text(isChosen(entry)
                            ? ATHLTHLocalization.choose(english: "Added", norwegian: "Lagt til")
                            : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"))
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    }
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSelect(entry))
            .opacity(canSelect(entry) || isChosen(entry) || pickerRules?.working == entry.id ? 1 : 0.4)
            .background(ATHLTHTheme.cardWarm.opacity(0.5))
            .accessibilityLabel(addLabel(entry))
            .accessibilityIdentifier("exercise-grid-add-" + entry.id.uuidString)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(ATHLTHTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(
                    ATHLTHPlanDesign.outline,
                    lineWidth: 0.8
                )
        }
        .accessibilityIdentifier("exercise-grid-selection-card-" + entry.id.uuidString)
    }

    private func exerciseGridContent(
        _ entry: ExerciseLibraryEntry,
        compact: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ExerciseArtwork(entry: entry, size: compact ? 72 : 64)
                .equatable()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 3)

            Text(
                ATHLTHLibraryName.exerciseCard(
                    library.libraryRowName(entry),
                    grid: true
                )
            )
            .font(
                compact
                    ? .system(size: 12.5, weight: .semibold)
                    : .subheadline.weight(.semibold)
            )
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .lineLimit(2)
            .minimumScaleFactor(0.87)
            .truncationMode(.tail)
            .accessibilityLabel(library.libraryRowName(entry))
            .multilineTextAlignment(.leading)

            Text(
                entry.shownBodyPart.map(library.localizedBodyPartTitle)
                    ?? entry.category ?? ""
            )
            .font(compact ? .caption2 : .caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .lineLimit(1)

            if let difficulty = entry.difficulty {
                Text(library.localizedDifficultyTitle(difficulty))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let attribution = entry.exercise.sharedAttributionText {
                Text(attribution)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func exerciseGridCard(_ entry: ExerciseLibraryEntry) -> some View {
        exerciseGridContent(entry)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 161, alignment: .topLeading)
            .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
            }
    }

    private func exerciseRow(_ entry: ExerciseLibraryEntry) -> some View {
        HStack(spacing: 13) {
            ExerciseArtwork(entry: entry, size: isWorkoutPicker ? 48 : 68)
                .equatable()

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(ATHLTHLibraryName.exerciseCard(library.libraryRowName(entry), grid: false))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .accessibilityLabel(library.libraryRowName(entry))

                    if entry.source == .custom {
                        Text(ATHLTHLocalization.choose(
                             english: "CUSTOM", norwegian: "EGEN"
                         ))
                            .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
                            .foregroundStyle(ATHLTHTheme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(ATHLTHTheme.accent.opacity(0.10), in: Capsule())
                    }
                }

                Text(
                    [
                        entry.shownBodyPart.map(library.localizedBodyPartTitle),
                        (entry.isOpenStrength ? nil : ExerciseLibraryStore.browseEquipment(entry).first.map(library.localizedEquipmentTitle))
                    ]
                    .compactMap { $0 }
                    .joined(separator: " · ")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if let attribution = entry.exercise.sharedAttributionText {
                    Text(attribution)
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let difficulty = entry.difficulty {
                    Text(library.localizedDifficultyTitle(difficulty))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if !isWorkoutPicker, let last = strengthHistoryIndex.summary(
                    id: entry.id, canonicalName: entry.canonicalName,
                    isCustom: entry.source == .custom
                ) {
                    ATHLTHLastWorkoutHistoryLabel(summary: last)
                        .padding(.top, 2)
                }

                if isWorkoutPicker, let count = selectedExerciseCounts[entry.id], count > 0 {
                    Label(
                        count == 1
                            ? ATHLTHLocalization.choose(english: "In workout", norwegian: "I økten")
                            : ATHLTHLocalization.choose(
                                english: "In workout · " + String(count),
                                norwegian: "I økten · " + String(count)
                            ),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(ATHLTHTheme.accent.opacity(0.09), in: Capsule())
                }
            }

            Spacer(minLength: 4)

            if !isWorkoutPicker {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                Color.clear.frame(width: 70, height: 1)
            }
        }
        .athlthExerciseLibraryRowChrome(isWorkoutPicker: isWorkoutPicker)
    }
}

/// The same list-card surface for individual and compound exercises.
extension View {
    func athlthExerciseLibraryRowChrome(isWorkoutPicker: Bool) -> some View {
        self
        .padding(12)
        .background(
            LinearGradient(
                colors: [
                    ATHLTHTheme.card,
                    ATHLTHTheme.cardWarm
                        .opacity(0.62)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 20,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 20,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.72),
                lineWidth: 0.8
            )
        }
        .shadow(color: ATHLTHTheme.accentDeep.opacity(0.05),
                radius: isWorkoutPicker ? 0 : 4, x: 0, y: 2)
    }
}

/// One pinned selection footer for single and compound library exercises.
struct ATHLTHExerciseSelectionFooter: View {
    var title: String? = nil
    var disabled = false
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: action) {
                Label(
                    title ?? ATHLTHLocalization.choose(
                        english: "Add to workout", norwegian: "Legg til i økten"
                    ),
                    systemImage: "plus.circle.fill"
                )
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 62)
                .background(
                    LinearGradient(
                        colors: [ATHLTHTrainDesign.bronze, ATHLTHTrainDesign.gold],
                        startPoint: .leading, endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 24)
                )
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .opacity(disabled ? 0.45 : 1)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .accessibilityIdentifier("athlth-exercise-add-to-workout")
        }
        .background(ATHLTHTrainDesign.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ATHLTHTrainDesign.rule.opacity(0.5))
                .frame(height: 0.7)
        }
    }
}

struct ExerciseDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @ObservedObject private var norwegianTranslations = NorwegianExerciseAutoTranslation.shared
    @State private var detailTranslationConfig: TranslationSession.Configuration?
    @State private var showOriginalEnglish = false
    @State private var galleryPage: Int? = 0
    @State private var instructionsAsList = false
    @State private var languageStatus: LanguageAvailability.Status = .unsupported

    let entry: ExerciseLibraryEntry
    let selectionTitle: String?
    let onSelect: ((ExerciseLibraryEntry) -> Void)?
    var onDeleted: (() -> Void)? = nil
    var selectionDisabled = false
    var workoutEditor: AnyView? = nil
    var onClose: (() -> Void)? = nil
    var marketplaceRatingAction: (() -> Void)? = nil
    var marketplaceExtraActions: AnyView? = nil
    var closesWithCross = false

    @State private var showingDelete = false
    @State private var showingEdit = false
    @State private var exerciseAction: ExerciseAction?
    @State private var scheduledExerciseDate = Date().addingTimeInterval(3600)
    @State private var pendingExerciseLaunch: PlannedSession?
    @State private var showingExerciseLaunch = false
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    private enum ExerciseAction: String, Identifiable {
        case plan, train, challenge
        var id: String { rawValue }
    }

    private var exerciseActionBlock: WorkoutTemplateBlock {
        ATHLTHRunningLibraryExerciseAdapter.block(for: currentEntry, phase: .main)
    }

    private var exerciseActionActivity: ATHLTHPlannedWorkoutType {
        let block = exerciseActionBlock
        if block.kind == .run { return block.cardioActivity == .walking ? .walking : .running }
        return .strength
    }

    private var exerciseChallengeActivity: ATHLTHQuickStartActivity {
        switch exerciseActionActivity {
        case .running: return .running
        case .walking: return .walking
        default: return .strength
        }
    }

    private var canStartExercise: Bool {
        phoneWorkout.active == nil && strengthWorkout.activeWorkout == nil &&
        !watchConnection.hasActiveWatchWorkout && !ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
    }

    @ViewBuilder
    private func exerciseActionSheet(_ action: ExerciseAction) -> some View {
        let block = exerciseActionBlock
        let title = library.localizedExerciseName(currentEntry)
        let activity = exerciseActionActivity
        switch action {
        case .plan:
            WorkoutTemplateBuilderView(
                initialTitle: title, initialBlocks: [block], initialPhase: .main,
                draftContext: "library-exercise-plan-\(currentEntry.id.uuidString)",
                plannedDate: scheduledExerciseDate, initialActivity: activity,
                onScheduledTimeChanged: { scheduledExerciseDate = $0 },
                onAddStandalone: { workout in
                    guard session.signedIn, scheduledExerciseDate > Date() else { return false }
                    var scheduled = workout
                    scheduled.scheduledStart = scheduledExerciseDate
                    session.addStandalonePlannedSession(scheduled)
                    return true
                }
            )
        case .train:
            ATHLTHLibraryWorkoutLaunchSheet(
                title: title, summary: "", category: activity.rawValue,
                symbol: activity.symbol, difficulty: currentEntry.difficulty,
                durationMinutes: nil, originalBlocks: [block], savedBlocks: nil,
                savedOptions: .init()
            ) { blocks, options, choice in
                guard canStartExercise else { return }
                var workout = PlannedSession(
                    id: UUID(), title: title, kind: activity.scratchWorkoutKind,
                    scheduledStart: nil, durationMinutes: nil,
                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                    routeID: nil, exercises: [], notes: nil
                )
                workout.workoutCategory = activity.rawValue
                workout.workoutBlocks = options.applyingStepSongs(to: blocks)
                workout.audioCoachConfiguration = options.audioCoachConfiguration
                workout.spotifyPlaylist = options.spotifyPlaylist
                workout.spotifyAutoplayOnStart = options.spotifyAutoplayOnStart
                workout.spotifyIntervalTrack = options.spotifyIntervalTrack
                let report = ATHLTHWorkoutExerciseBinding.bind(&workout, library: library.allExercises)
                guard report.isReady else {
                    shareError = ATHLTHLocalization.choose(
                        english: "Could not link exercise", norwegian: "Kunne ikke koble øvelsen til biblioteket")
                    exerciseAction = nil
                    return
                }
                pendingExerciseLaunch = workout
                exerciseAction = nil
            }
        case .challenge:
            ATHLTHCompetitionCreationView(initialActivity: exerciseChallengeActivity,
                advanced: true, initialFormat: .duel, preselectedExerciseID: currentEntry.id)
        }
    }

    @State private var exerciseHistory: [StrengthWorkoutLog] = []
    @State private var preparedShare: MessageShareDraft?
    @StateObject private var marketplace = ATHLTHExerciseMarketplaceStore()
    @State private var marketplaceFeedback: String?

    private func refreshExerciseHistory() {
        exerciseHistory = strengthWorkout.isLoaded(for: session.profile.userID)
            ? strengthWorkout.workoutHistory : []
    }
    @State private var shareError: String?

    private var currentEntry: ExerciseLibraryEntry {
        library.entry(withID: entry.id) ?? entry
    }

    private var displayedSummary: String? {
        showOriginalEnglish
            ? currentEntry.summary
            : library.localizedExerciseSummary(currentEntry)
    }

    private var displayedInstructions: [String] {
        showOriginalEnglish
            ? currentEntry.exercise.instructions
            : library.localizedExerciseInstructions(currentEntry)
    }

    private var displayedTips: [String] {
        showOriginalEnglish
            ? currentEntry.tips
            : library.localizedExerciseTips(currentEntry)
    }

    /// Both the title subtitle and the detail history use the same completed
    /// workout source; no planned sets or exercises from other athletes.
    private var lastExerciseCompletion: ATHLTHLibraryWorkoutHistory.Summary? {
        ATHLTHLibraryWorkoutHistory.strengthExercise(
            id: currentEntry.id,
            canonicalName: currentEntry.canonicalName,
            isCustom: currentEntry.source == .custom,
            workouts: exerciseHistory
        )
    }

    private var exerciseProgress: ATHLTHExerciseProgress.Summary {
        ATHLTHExerciseProgress.summary(
            exerciseID: currentEntry.id,
            name: currentEntry.canonicalName,
            isCustom: currentEntry.source == .custom,
            workouts: exerciseHistory,
            reference: currentEntry.exercise.snapshot
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                artwork
                if let workoutEditor { workoutEditor }

                VStack(alignment: .leading, spacing: 5) {
                    Text(library.localizedExerciseName(currentEntry))
                         .font(.system(size: 31, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        [
                            currentEntry.shownBodyPart.map(library.localizedBodyPartTitle),
                            currentEntry.difficulty.map(library.localizedDifficultyTitle),
                            currentEntry.isOpenStrength ? nil
                                : currentEntry.exercise.equipment.first.map(library.localizedEquipmentTitle)
                        ]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                    )
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)

                    // Quiet completion metadata belongs below the exercise
                    // name, not in a full-size card above the instructions.
                    if let last = lastExerciseCompletion {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.caption2)
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Last completed",
                                    norwegian: "Sist gjennomført"
                                ) + ": " +
                                last.date.formatted(date: .abbreviated, time: .omitted) +
                                (last.result.map { " · " + $0 } ?? "")
                            )
                            .font(.caption2)
                            .lineLimit(2)
                        }
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .padding(.top, 4)
                        .accessibilityIdentifier("athlth-exercise-last-completed")
                    }

                    if let attribution = currentEntry.exercise.sharedAttributionText {
                        Text(attribution)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let basis = currentEntry.exercise.coachLoadBasis {
                        Label(basis.localizedTitle, systemImage: "scalemass")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .accessibilityIdentifier("exercise-detail-coach-load-basis")
                    }
                }

                if let summary = displayedSummary, !summary.isEmpty {
                    detailCard(ATHLTHLocalization.choose(
                        english: "About the exercise", norwegian: "Om øvelsen"
                    ), symbol: "dumbbell") {
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if ATHLTHLocalization.isNorwegian,
                   currentEntry.source == .repDB,
                   languageStatus == .supported,
                   detailTranslationConfig == nil {
                    Button {
                        // iOS asks before installing the language resources.
                        detailTranslationConfig =
                            NorwegianExerciseAutoTranslation.configuration()
                    } label: {
                        Label("Oversett øvelsesbeskrivelsen til norsk",
                              systemImage: "character.book.closed")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }

                if !displayedInstructions.isEmpty {
                    detailCard(ATHLTHLocalization.choose(
                        english: "How to perform",
                        norwegian: "Slik utfører du øvelsen"
                    )) {
                        HStack(spacing: 12) {
                            if ATHLTHLocalization.isNorwegian,
                               currentEntry.source == .repDB {
                                Button(showOriginalEnglish ? "Vis norsk" : "Vis original (EN)") {
                                    showOriginalEnglish.toggle()
                                }
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .accessibilityIdentifier("athlth-exercise-language-toggle")
                            }
                            Spacer(minLength: 0)
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    instructionsAsList.toggle()
                                }
                            } label: {
                                Label(
                                    instructionsAsList
                                        ? ATHLTHLocalization.choose(
                                            english: "Show illustrations",
                                            norwegian: "Vis med bilder"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "Show as list",
                                            norwegian: "Vis som liste"
                                        ),
                                    systemImage: instructionsAsList
                                        ? "photo.on.rectangle" : "list.bullet"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(Array(displayedInstructions.enumerated()), id: \.offset) {
                            index, instruction in
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                    .frame(width: 32, height: 32)
                                    .background(
                                        ATHLTHTrainDesign.paleGold.opacity(0.55),
                                        in: Circle()
                                    )
                                Text(instruction)
                                    .font(.subheadline)
                                    .foregroundStyle(ATHLTHTrainDesign.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 5)
                                if !instructionsAsList {
                                    if index == 0 {
                                        ExerciseArtwork(entry: currentEntry, size: 102)
                                            .accessibilityHidden(true)
                                    } else if index == 1,
                                              let middleURL = ExerciseLibraryStore.originalArtworkMiddleURL(for: currentEntry) {
                                        peakExerciseArtwork(middleURL, size: 102, isMiddle: true)
                                            .accessibilityHidden(true)
                                    } else if index == (ExerciseLibraryStore.originalArtworkMiddleURL(for: currentEntry) == nil ? 1 : 2),
                                              let peakURL = currentEntry.imagePeakURL,
                                              peakURL != currentEntry.imageStartURL {
                                        peakExerciseArtwork(peakURL, size: 102)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                ATHLTHTrainDesign.paper,
                                in: RoundedRectangle(cornerRadius: 17)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 17)
                                    .stroke(ATHLTHTrainDesign.rule.opacity(0.45),
                                            lineWidth: 0.7)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }

                if let videoURL = currentEntry.exercise.videoURL {
                    detailCard(ATHLTHLocalization.choose(
                        english: "Demonstration", norwegian: "Demonstrasjon"
                    )) {
                        ATHLTHExerciseVideoPlayer(url: videoURL)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 16))

                        if !videoURL.isFileURL {
                            Link(destination: videoURL) {
                                Label(ATHLTHLocalization.choose(
                                    english: "Open video source",
                                    norwegian: "Åpne videokilden"
                                ), systemImage: "arrow.up.right.square")
                                    .font(.caption.weight(.semibold))
                            }
                        } else {
                            Label(ATHLTHLocalization.choose(
                                english: "Private on-device video",
                                norwegian: "Privat video lagret på enheten"
                            ), systemImage: "iphone")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if !displayedTips.isEmpty {
                    detailCard("Tips") {
                        ForEach(displayedTips, id: \.self) { tip in
                            Label(tip, systemImage: "lightbulb.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if currentEntry.source == .repDB {
                    Link(destination: URL(string: "https://repdb.co")!) {
                        Label("Exercise data by RepDB", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.semibold))
                    }
                }

                if currentEntry.source == .custom &&
                   currentEntry.exercise.sharedSourceExerciseID == nil &&
                   (currentEntry.exercise.originalCreatorID == nil ||
                    currentEntry.exercise.originalCreatorID == session.profile.userID) &&
                   (currentEntry.exercise.resolvedVisibility.shareable ||
                    marketplace.isPublished(currentEntry.id)) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(ATHLTHLocalization.choose(
                            english: "Exercise Marketplace",
                            norwegian: "Øvelsesmarked"
                        ))
                        .font(.subheadline.weight(.semibold))
                        Text(ATHLTHLocalization.choose(
                            english: "Publishing is optional. Your exercise becomes visible to other ATHLTH athletes; private media stays on this device.",
                            norwegian: "Publisering er valgfritt. Øvelsen blir synlig for andre utøvere, men private bilder og videoer forblir på enheten."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Button {
                            Task {
                                let success: Bool
                                if marketplace.isPublished(currentEntry.id) {
                                    success = await marketplace.remove(
                                        currentEntry.id, ownerID: session.profile.userID
                                    )
                                } else {
                                    success = await marketplace.publish(
                                        currentEntry, library: library,
                                        ownerID: session.profile.userID,
                                        username: session.profile.username
                                    )
                                }
                                if success {
                                    if currentEntry.exercise.resolvedVisibility.shareable &&
                                        !marketplace.isPublished(currentEntry.id) {
                                        var unpublished = currentEntry.exercise
                                        unpublished.visibility = .privateOnly
                                        unpublished.isVisibleOutsideOwnerLibrary = false
                                        library.updateCustomExercise(unpublished)
                                    }
                                    marketplaceFeedback = ATHLTHLocalization.choose(
                                        english: "Marketplace updated.",
                                        norwegian: "Øvelsesmarkedet er oppdatert."
                                    )
                                }
                            }
                        } label: {
                            Label(
                                marketplace.isPublished(currentEntry.id)
                                    ? ATHLTHLocalization.choose(
                                        english: "Unpublish exercise",
                                        norwegian: "Fjern fra markedet"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "Publish to marketplace",
                                        norwegian: "Publiser på markedsplass"
                                    ),
                                systemImage: marketplace.isPublished(currentEntry.id)
                                    ? "eye.slash" : "globe"
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTheme.premiumGold)
                        .disabled(marketplace.isWorking)
                        if let message = marketplace.errorMessage ?? marketplaceFeedback {
                            Text(message)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(15)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                }

                // Technique and tips come first. Progress is a compact,
                // opt-in detail at the bottom rather than the second card.
                ATHLTHExerciseProgressView(progress: exerciseProgress)

                let useCases = ExerciseLibraryStore.exerciseUseCases(currentEntry)
                if !useCases.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(english: "Training uses", norwegian: "Bruksområder"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                        Text(useCases.map(ExerciseLibraryStore.localizedExerciseUseCase).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("exercise-detail-training-uses")
                }

                if currentEntry.source == .custom {
                    Button("Delete Custom Exercise", role: .destructive) {
                        showingDelete = true
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding()
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Exercise", norwegian: "Øvelse"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if marketplaceRatingAction != nil || marketplaceExtraActions != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let marketplaceRatingAction {
                            Button(ATHLTHLocalization.choose(english: "Rate", norwegian: "Gi vurdering"),
                                   systemImage: "star", action: marketplaceRatingAction)
                        }
                        if let marketplaceExtraActions { marketplaceExtraActions }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            } else {
            if ATHLTHPersonalExerciseSharing.isEligible(
                currentEntry, ownerID: session.profile.userID
            ) && currentEntry.exercise.resolvedVisibility.shareable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        do {
                            preparedShare = try ATHLTHShareDraftFactory.exercise(
                                currentEntry, ownerID: session.profile.userID,
                                creatorUsername: session.profile.username,
                                savedExercises: library.customExercises
                            )
                        } catch {
                            shareError = error.localizedDescription
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Share exercise", norwegian: "Del øvelse"
                    ))
                }
            }
            if currentEntry.source == .custom {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingEdit = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Edit exercise", norwegian: "Rediger øvelse"
                    ))
                }
            }
            if session.signedIn && onSelect == nil && workoutEditor == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            scheduledExerciseDate = Date().addingTimeInterval(3600)
                            exerciseAction = .plan
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Plan in workout", norwegian: "Planlegg i økt"),
                                  systemImage: "calendar.badge.plus")
                        }
                        Button {
                            exerciseAction = .train
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Train now", norwegian: "Tren nå"),
                                  systemImage: "play.fill")
                        }
                        .disabled(!canStartExercise)
                        Button {
                            exerciseAction = .challenge
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Challenge a friend", norwegian: "Utfordre en venn"),
                                  systemImage: "trophy")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Exercise actions", norwegian: "Øvelseshandlinger"))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                LibraryFavoriteButton(
                    kind: .exercise,
                    itemID: currentEntry.id.uuidString,
                    title: library.localizedExerciseName(currentEntry),
                    subtitle: [
                        currentEntry.shownBodyPart.map(library.localizedBodyPartTitle),
                        currentEntry.exercise.equipment.first.map(library.localizedEquipmentTitle)
                    ].compactMap { $0 }.joined(separator: " · "),
                    icon: "dumbbell.fill"
                )
            }
            if let onClose {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onClose) {
                        if closesWithCross {
                            Image(systemName: "xmark")
                        } else {
                            Text(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
                        }
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
                    .accessibilityIdentifier("athlth-exercise-detail-close")
                }
            }
            }
        }
        .onAppear { refreshExerciseHistory() }
        .task(id: session.profile.userID) { await favorites.refresh() }
        .sheet(item: $exerciseAction, onDismiss: {
            if pendingExerciseLaunch != nil && canStartExercise && session.signedIn {
                showingExerciseLaunch = true
            } else {
                pendingExerciseLaunch = nil
            }
        }) { action in
            AnyView(exerciseActionSheet(action))
        }
        .fullScreenCover(isPresented: $showingExerciseLaunch, onDismiss: {
            pendingExerciseLaunch = nil
        }) {
            if let workout = pendingExerciseLaunch {
                StructuredWorkoutSessionView(workout: workout)
                    .environmentObject(session)
            }
        }
        .onChange(of: session.profile.userID) { _, _ in
            exerciseAction = nil
            pendingExerciseLaunch = nil
            showingExerciseLaunch = false
        }
        .task(id: currentEntry.id) {
            if currentEntry.source == .custom &&
               currentEntry.exercise.sharedSourceExerciseID == nil {
                _ = await marketplace.publicationExists(currentEntry.id)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { _ in
            refreshExerciseHistory()
        }
        .sheet(isPresented: $showingEdit) {
            CustomExerciseEditorView(editing: currentEntry)
        }
        .sheet(item: $preparedShare) { draft in
            ATHLTHShareSheet(draft: draft)
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not share exercise", norwegian: "Kunne ikke dele øvelsen"
            ),
            isPresented: Binding(
                get: { shareError != nil },
                set: { if !$0 { shareError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareError ?? "")
        }
        .task(id: currentEntry.id) {
            guard ATHLTHLocalization.isNorwegian,
                  currentEntry.source == .repDB else { return }
            languageStatus = await NorwegianExerciseAutoTranslation.availabilityStatus()
            if languageStatus == .installed {
                detailTranslationConfig = NorwegianExerciseAutoTranslation.configuration()
            }
        }
        .translationTask(detailTranslationConfig) { session in
            let exercise = currentEntry
            guard exercise.source == .repDB else { return }
            let raw = [exercise.name]
                + [exercise.summary].compactMap { $0 }
                + exercise.exercise.instructions
                + exercise.tips
            await norwegianTranslations.translate(
                texts: raw, using: session, batchSize: 14
            )
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let onSelect {
                ATHLTHExerciseSelectionFooter(title: selectionTitle, disabled: selectionDisabled) {
                    onSelect(currentEntry)
                    dismiss()
                }
            }
        }
        .confirmationDialog(
            "Delete this custom exercise?",
            isPresented: $showingDelete,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Delete", norwegian: "Slett"
            ), role: .destructive) {
                Task {
                    // Do not leave a public listing online when its
                    // owner deletes the original exercise.
                    if currentEntry.exercise.sharedSourceExerciseID == nil,
                       currentEntry.exercise.ownerID == session.profile.userID {
                        guard let existing = await marketplace.publicationExists(
                            currentEntry.id
                        ) else {
                            marketplaceFeedback = marketplace.errorMessage ??
                                ATHLTHLocalization.choose(
                                    english: "Could not verify public access. Try again online.",
                                    norwegian: "Kunne ikke kontrollere publiseringen. Prøv igjen med nett."
                                )
                            return
                        }
                        if existing {
                            guard await marketplace.remove(
                                currentEntry.id,
                                ownerID: session.profile.userID
                            ) else {
                                marketplaceFeedback = marketplace.errorMessage
                                return
                            }
                        }
                    }
                    library.deleteCustomExercise(currentEntry.id)
                    if let onDeleted { onDeleted() } else { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var artwork: some View {
        let hasPeakArtwork = currentEntry.imagePeakURL != nil &&
            currentEntry.imagePeakURL != currentEntry.imageStartURL
        let hasMuscleArtwork = !currentEntry.exercise.primaryMuscles.isEmpty ||
            !currentEntry.exercise.secondaryMuscles.isEmpty
        let middleURL = ExerciseLibraryStore.originalArtworkMiddleURL(for: currentEntry)
        let peakPage = middleURL == nil ? 1 : 2
        let musclePage = peakPage + (hasPeakArtwork ? 1 : 0)
        let numberOfPages = musclePage + (hasMuscleArtwork ? 1 : 0)
        let tileSize: CGFloat = 280

        return VStack(alignment: .leading, spacing: 9) {
            ScrollView(.horizontal) {
                HStack(spacing: 11) {
                    ExerciseArtwork(entry: currentEntry, size: tileSize)
                        .id(0)
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Exercise starting position",
                            norwegian: "Øvelsens startposisjon"
                        ))
                    if let middleURL {
                        peakExerciseArtwork(middleURL, size: tileSize, isMiddle: true)
                            .id(1)
                    }
                    if hasPeakArtwork, let peakURL = currentEntry.imagePeakURL {
                        peakExerciseArtwork(peakURL, size: tileSize)
                            .id(peakPage)
                    }
                    if hasMuscleArtwork {
                        ExerciseMuscleGalleryTile(
                            primaryMuscles: currentEntry.exercise.primaryMuscles,
                            secondaryMuscles: currentEntry.exercise.secondaryMuscles,
                            size: tileSize
                        )
                        .id(musclePage)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 13)
                .padding(.vertical, 13)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $galleryPage)
            .frame(height: tileSize + 26)

            HStack(spacing: 10) {
                Text("\(min((galleryPage ?? 0) + 1, numberOfPages)) / \(numberOfPages)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                Spacer()
                if hasMuscleArtwork {
                    Label(ATHLTHLocalization.choose(
                        english: "Swipe for muscles used",
                        norwegian: "Sveip for muskler i bruk"
                    ), systemImage: "hand.draw")
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .lineLimit(1)
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        galleryPage = max((galleryPage ?? 0) - 1, 0)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 34, height: 34)
                        .background(ATHLTHTrainDesign.paper, in: Circle())
                }
                .disabled((galleryPage ?? 0) == 0)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Previous image", norwegian: "Forrige bilde"
                ))
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        galleryPage = min((galleryPage ?? 0) + 1, numberOfPages - 1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 34, height: 34)
                        .background(ATHLTHTrainDesign.paper, in: Circle())
                }
                .disabled((galleryPage ?? 0) >= numberOfPages - 1)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Next image", norwegian: "Neste bilde"
                ))
            }
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .padding(.horizontal, 13)
            .padding(.bottom, 12)
        }
        .athlthTrainPaper()
        .onChange(of: currentEntry.id) { _, _ in galleryPage = 0 }
    }

    private func peakExerciseArtwork(
        _ url: URL, size: CGFloat = 160, isMiddle: Bool = false
    ) -> some View {
        Group {
            if url.isFileURL {
                ATHLTHLocalExerciseThumbnailView(url: url, size: size, fallbackSymbol: "dumbbell.fill",
                    fitsImage: !(isMiddle || currentEntry.sourceIdentifier == "athlth-native-weighted-plank"))
            } else {
                ATHLTHStorageImage(url: url, offlineExerciseArtwork: true) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    default:
                        Color.clear
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .background(ExerciseMuscleGalleryTile.warmBeige)
         .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: isMiddle ? "Exercise mid-movement position" : "Exercise movement position",
            norwegian: isMiddle ? "Øvelsens mellomposisjon" : "Øvelsens bevegelsesposisjon"
        ))
    }

    private func detailCard<Content: View>(
        _ title: String,
        symbol: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(
                            LinearGradient(
                                colors: [
                                    ATHLTHTrainDesign.gold,
                                    ATHLTHTrainDesign.bronze
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Circle()
                        )
                        .accessibilityHidden(true)
                } else {
                    Capsule()
                        .fill(ATHLTHTrainDesign.gold)
                        .frame(width: 3, height: 19)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 21, weight: .medium, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
            }
            content()
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
    }

}

struct CustomExerciseEditorView: View {
    let editing: ExerciseLibraryEntry?
    /// Allows the active-workout queue to use a newly created exercise
    /// immediately, without requiring a second search in the library.
    var onSaved: ((ExerciseLibraryEntry) -> Void)? = nil
    var onSavedCompound: (() -> Void)? = nil

    init(
        editing: ExerciseLibraryEntry? = nil,
        onSavedCompound: (() -> Void)? = nil,
        onSaved: ((ExerciseLibraryEntry) -> Void)? = nil
    ) {
        self.editing = editing
        self.onSaved = onSaved
        self.onSavedCompound = onSavedCompound
        _name = State(initialValue: editing?.exercise.name ?? "")
        _activityCategory = State(initialValue: editing?.exercise.activityCategory ?? .strength)
        _assessmentMethod = State(initialValue: editing?.exercise.assessmentMethod)
        _primaryMuscles = State(initialValue: Set(
            ExerciseMuscleGroup.allCases.filter {
                editing?.exercise.primaryMuscles.contains($0.rawValue) ?? false
            }
        ))
        _secondaryMuscles = State(initialValue: Set(
            ExerciseMuscleGroup.allCases.filter {
                editing?.exercise.secondaryMuscles.contains($0.rawValue) ?? false
            }
        ))
        _selectedEquipment = State(initialValue: editing?.exercise.equipment ?? [])
        _coachLoadBasis = State(initialValue: editing?.exercise.coachLoadBasis)
        _instructions = State(initialValue: editing?.exercise.instructions.joined(separator: "\n") ?? "")
        _visibility = State(initialValue:
            editing?.exercise.sharedSourceExerciseID == nil
                ? (editing?.exercise.resolvedVisibility ?? .privateOnly)
                : .privateOnly)
        _videoURLText = State(initialValue: editing?.exercise.videoURL.flatMap {
            $0.isFileURL ? nil : $0.absoluteString
        } ?? "")
    }

    private var previewVideoURL: URL? {
        if removingExistingVideo {
            return importedVideoURL ?? cleanVideoURL
        }
        return importedVideoURL ?? cleanVideoURL ?? editing?.exercise.videoURL
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @StateObject private var marketplace = ATHLTHExerciseMarketplaceStore()
    @State private var friendShareDraft: MessageShareDraft?
    @State private var savingExercise = false
    @State private var pendingPublicExerciseID: UUID?
    @State private var choosingMuscles: MuscleSelectionRole?

    private enum MuscleSelectionRole: String, Identifiable {
        case primary
        case secondary
        var id: String { rawValue }
    }

    @State private var name = ""
    @State private var activityCategory: ATHLTHExerciseActivity = .strength
    @State private var intervalBlocks: [WorkoutTemplateBlock] = []
    @State private var intervalEditorBlocks: [WorkoutTemplateBlock] = []
    @State private var showingIntervalEditor = false

    private var canCreateInterval: Bool {
        editing == nil && onSavedCompound != nil &&
        (activityCategory == .walking || activityCategory == .running)
    }
    private var usesInterval: Bool { canCreateInterval && !intervalBlocks.isEmpty }

    private func openIntervalEditor() {
        let seed = ATHLTHIntervalRecipeEditing.newSeed(in: .main,
            walking: activityCategory == .walking, activeRecovery: true,
            entries: library.selectableExercises)
        guard let id = seed.first?.groupID else { return }
        intervalEditorBlocks = usesInterval ? intervalBlocks :
            (ATHLTHIntervalGroupEditing.individualSteps(in: seed, groupID: id,
                keepingEditableGroup: true) ?? seed)
        showingIntervalEditor = true
    }

    private var exerciseFormatRow: some View {
        HStack {
            Label(ATHLTHLocalization.choose(english: "Format", norwegian: "Format"),
                  systemImage: "square.stack.3d.up")
            Spacer()
            Menu {
                Button(ATHLTHLocalization.choose(english: "Standard", norwegian: "Standard")) {
                    intervalBlocks = []
                }
                Button(ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervall")) {
                    openIntervalEditor()
                }
            } label: {
                HStack(spacing: 5) {
                    Text(usesInterval
                        ? ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervall")
                        : ATHLTHLocalization.choose(english: "Standard", norwegian: "Standard"))
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Choose format", norwegian: "Velg format"))
        }
        .accessibilityIdentifier("exercise-studio-format")
    }
    @State private var assessmentMethod: ATHLTHAssessmentMethod?
    @State private var primaryMuscles:
        Set<ExerciseMuscleGroup> = []
    @State private var secondaryMuscles:
        Set<ExerciseMuscleGroup> = []
    @State private var selectedEquipment: [String] = []
    @State private var coachLoadBasis: ATHLTHStrengthLoadBasis?
    @State private var equipmentQuery = ""
    @State private var equipmentPickerQuery = ""
    @State private var showingEquipmentPicker = false
    @State private var instructions = ""
    @State private var visibility: ATHLTHExerciseVisibility = .privateOnly
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImageData: Data?
    @State private var renderedExerciseImage: UIImage?
    @State private var videoURLText = ""
    @State private var showingVideoImporter = false
    @State private var importedVideoURL: URL?
    @State private var removingExistingVideo = false
    @State private var isImportingVideo = false
    @State private var didSaveExercise = false
    @State private var studioError: String?
    private var equipmentSuggestions: [String] {
        ATHLTHExerciseEquipmentSuggestions.suggestions(
            for: equipmentQuery,
            options: library.equipmentOptions.filter { option in
                !selectedEquipment.contains(where: {
                    ATHLTHExerciseEquipmentSuggestions.normalized($0) ==
                    ATHLTHExerciseEquipmentSuggestions.normalized(option)
                })
            },
            localizedTitle: library.localizedEquipmentTitle
        )
    }

    private var resolvedEquipment: [String] {
        var items = selectedEquipment
        let typed = equipmentQuery
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for item in typed where !items.contains(where: {
            ATHLTHExerciseEquipmentSuggestions.normalized($0) ==
                ATHLTHExerciseEquipmentSuggestions.normalized(item)
        }) {
            items.append(item)
        }
        return items
    }

    @ViewBuilder
    private var strengthLoadBasisEditor: some View {
        if activityCategory == .strength {
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Weight registration",
                        norwegian: "Registrering av vekt"
                    ),
                    systemImage: "scalemass"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)

                Picker(
                    ATHLTHLocalization.choose(
                        english: "How is the weight recorded?",
                        norwegian: "Hvordan registreres vekten?"
                    ),
                    selection: $coachLoadBasis
                ) {
                    Text(ATHLTHLocalization.choose(
                        english: "Not specified", norwegian: "Ikke angitt"
                    )).tag(nil as ATHLTHStrengthLoadBasis?)
                    Text(ATHLTHLocalization.choose(
                        english: "Total weight (kg)", norwegian: "Totalvekt (kg)"
                    )).tag(ATHLTHStrengthLoadBasis.totalKilograms as ATHLTHStrengthLoadBasis?)
                    Text(ATHLTHLocalization.choose(
                        english: "Weight per hand (kg)", norwegian: "Vekt per hånd (kg)"
                    )).tag(ATHLTHStrengthLoadBasis.kilogramsPerHand as ATHLTHStrengthLoadBasis?)
                    Text(ATHLTHLocalization.choose(
                        english: "Machine stack (kg)", norwegian: "Maskinvekt (kg)"
                    )).tag(ATHLTHStrengthLoadBasis.machineStackKilograms as ATHLTHStrengthLoadBasis?)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("exercise-studio-coach-load-basis")

                Text(ATHLTHLocalization.choose(
                    english: "Helps ATHLTH Coach compare sessions correctly. For example, 20 kg per dumbbell is not 20 kg total. Choose only when you know how your exercise is measured.",
                    norwegian: "Hjelper ATHLTH Coach å sammenligne økter riktig. For eksempel er 20 kg per manual ikke 20 kg totalt. Velg bare når du vet hvordan øvelsen måles."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
    }

    private func addEquipment(_ raw: String) {
        for part in raw.split(separator: ",") {
            let clean = String(part).trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            guard !clean.isEmpty else { continue }
            if !selectedEquipment.contains(where: {
                ATHLTHExerciseEquipmentSuggestions.normalized($0) ==
                    ATHLTHExerciseEquipmentSuggestions.normalized(clean)
            }) {
                selectedEquipment.append(clean)
            }
        }
        equipmentQuery = ""
    }

    @ViewBuilder
    private var equipmentEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Equipment", norwegian: "Utstyr"
                    ),
                    systemImage: "dumbbell"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 2)
                Button {
                    equipmentPickerQuery = ""
                    showingEquipmentPicker = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Choose equipment", norwegian: "Velg utstyr"
                    ), systemImage: "square.grid.2x2")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .buttonStyle(.plain)
            }
            if !selectedEquipment.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(selectedEquipment, id: \.self) { option in
                            Button {
                                selectedEquipment.removeAll { $0 == option }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(library.localizedEquipmentTitle(option))
                                        .lineLimit(1)
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .background(ATHLTHPlanDesign.selectedSurface,
                                            in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(ATHLTHLocalization.choose(
                                english: "Remove", norwegian: "Fjern"
                            ) + " " + library.localizedEquipmentTitle(option))
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                TextField(
                    ATHLTHLocalization.choose(
                        english: "Search or type your equipment",
                        norwegian: "Søk eller skriv inn utstyr"
                    ),
                    text: $equipmentQuery
                )
                .font(.subheadline)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .onSubmit { addEquipment(equipmentQuery) }
                .accessibilityIdentifier("exercise-equipment-free-text")
                if !equipmentQuery.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty {
                    Button {
                        addEquipment(equipmentQuery)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Add custom equipment",
                        norwegian: "Legg til eget utstyr"
                    ))
                }
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 47)
            .background(ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 13))
            if !equipmentSuggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(equipmentSuggestions, id: \.self) { option in
                        Button {
                            addEquipment(option)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.left")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                Text(library.localizedEquipmentTitle(option))
                                    .font(.subheadline)
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Spacer()
                                Image(systemName: "plus")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            }
                            .frame(minHeight: 41)
                            .padding(.horizontal, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if option != equipmentSuggestions.last {
                            Divider().padding(.leading, 30)
                        }
                    }
                }
                .background(ATHLTHPlanDesign.canvas,
                            in: RoundedRectangle(cornerRadius: 12))
            }
            Text(ATHLTHLocalization.choose(
                english: "Suggestions appear while typing. Equipment not in the library can be entered freely.",
                norwegian: "Forslag vises mens du skriver. Utstyr som ikke finnes i biblioteket, kan legges til fritt."
            ))
            .font(.caption2)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(.vertical, 5)
    }

    private var equipmentSelectionSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(library.equipmentOptions.filter { option in
                        let query = ATHLTHExerciseEquipmentSuggestions.normalized(
                            equipmentPickerQuery
                        )
                        return query.isEmpty ||
                            ATHLTHExerciseEquipmentSuggestions.normalized(
                                option + " " + library.localizedEquipmentTitle(option)
                            ).contains(query)
                    }, id: \.self) { option in
                        let selected = selectedEquipment.contains(option)
                        Button {
                            if selected {
                                selectedEquipment.removeAll { $0 == option }
                            } else {
                                addEquipment(option)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "dumbbell")
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                Text(library.localizedEquipmentTitle(option))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Spacer()
                                Image(systemName: selected
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            }
                            .padding(14)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                        in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Choose equipment", norwegian: "Velg utstyr"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $equipmentPickerQuery,
                prompt: ATHLTHLocalization.choose(
                    english: "Search equipment", norwegian: "Søk etter utstyr"
                )
            )
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) {
                        showingEquipmentPicker = false
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func muscleSelectionRow(
        _ role: MuscleSelectionRole,
        compact: Bool = false
    ) -> some View {
        let selection = role == .primary ? primaryMuscles : secondaryMuscles
        let selected = ExerciseMuscleGroup.allCases.first(where: {
            selection.contains($0)
        })
        return Button {
            choosingMuscles = role
        } label: {
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        if let selected {
                            ATHLTHMuscleGroupIcon(group: selected, size: 28)
                        } else {
                            Image(systemName: "figure.arms.open")
                                .font(.system(size: 21))
                                .frame(width: 28, height: 28)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(role == .primary
                         ? ATHLTHLocalization.choose(
                             english: "Main muscle", norwegian: "Hovedmuskel"
                           )
                         : ATHLTHLocalization.choose(
                             english: "Secondary", norwegian: "Sekundær"
                           ))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
                    Text(muscleSelectionSummary(
                        selection,
                        empty: ATHLTHLocalization.choose(
                            english: "Choose", norwegian: "Velg"
                        )
                    ))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, minHeight: 91,
                       alignment: .topLeading)
                .padding(13)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 16))
            } else {
                HStack(spacing: 11) {
                    if let selected {
                        ATHLTHMuscleGroupIcon(group: selected, size: 31)
                            .frame(width: 37, height: 38)
                    } else {
                        Image(systemName: "figure.arms.open")
                            .font(.system(size: 18))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 37, height: 38)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(role == .primary
                             ? ATHLTHLocalization.choose(
                                english: "Primary muscle groups",
                                norwegian: "Primære muskelgrupper"
                               )
                             : ATHLTHLocalization.choose(
                                english: "Secondary muscle groups",
                                norwegian: "Sekundære muskelgrupper"
                               ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(muscleSelectionSummary(
                            selection,
                            empty: role == .primary
                                ? ATHLTHLocalization.choose(
                                    english: "Select at least one",
                                    norwegian: "Velg minst én"
                                  )
                                : ATHLTHLocalization.choose(
                                    english: "Optional", norwegian: "Valgfritt"
                                  )
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .frame(minHeight: 48)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel((role == .primary ? ATHLTHLocalization.choose(english: "Primary muscle", norwegian: "Hovedmuskel") : ATHLTHLocalization.choose(english: "Secondary", norwegian: "Sekundær")) +
            ", " + muscleSelectionSummary(selection, empty: ATHLTHLocalization.choose(english: "Choose", norwegian: "Velg")))
    }

    private func muscleSelectionSheet(_ role: MuscleSelectionRole) -> some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    ForEach(ExerciseMuscleGroup.allCases.sorted {
                        $0.title.localizedStandardCompare($1.title) ==
                            .orderedAscending
                    }) { muscle in
                        let isPrimary = primaryMuscles.contains(muscle)
                        let selected = role == .primary
                            ? isPrimary : secondaryMuscles.contains(muscle)
                        Button {
                            if role == .primary {
                                togglePrimary(muscle)
                            } else {
                                toggleSecondary(muscle)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                ATHLTHMuscleGroupIcon(
                                    group: muscle,
                                    size: 35,
                                    tint: selected
                                        ? Color.white : ATHLTHPlanDesign.accentInk
                                )
                                Text(muscle.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13))
                                }
                            }
                            .foregroundStyle(
                                selected ? Color.white : ATHLTHPlanDesign.ink
                            )
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(
                                selected
                                    ? ATHLTHPlanDesign.accentInk
                                    : ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 15)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(role == .secondary && isPrimary)
                        .opacity(role == .secondary && isPrimary ? 0.45 : 1)
                    }
                }
                .padding(16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(role == .primary
                ? ATHLTHLocalization.choose(
                    english: "Primary muscle groups", norwegian: "Primære muskelgrupper"
                )
                : ATHLTHLocalization.choose(
                    english: "Secondary muscle groups", norwegian: "Sekundære muskelgrupper"
                ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) {
                        choosingMuscles = nil
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var previewExerciseImage: UIImage? {
        renderedExerciseImage
    }

    private var firstPrimaryMuscle: ExerciseMuscleGroup? {
        ExerciseMuscleGroup.allCases.first { primaryMuscles.contains($0) }
    }

    private var exerciseVisibilityExplanation: String {
        switch visibility {
        case .privateOnly:
            return ATHLTHLocalization.choose(
                english: "Visible only to you. Nothing is published or shared.",
                norwegian: "Kun synlig for deg. Ingenting publiseres eller deles."
            )
        case .friends:
            return ATHLTHLocalization.choose(
                english: "Publish in the marketplace for mutual friends only. You can also share directly with selected friends.",
                norwegian: "Publiser på markedsplassen for gjensidige venner. Du kan også dele direkte med utvalgte venner."
            )
        case .publicListing:
            return ATHLTHLocalization.choose(
                english: "Publish the exercise details in the public ATHLTH catalog. Photos and local videos stay private.",
                norwegian: "Publiser øvelsens detaljer i ATHLTHs offentlige bibliotek. Bilder og lokale videoer forblir private."
            )
        }
    }

    private var exercisePreviewCard: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { bounds in
                ZStack {
                    LinearGradient(
                        colors: [
                            ATHLTHPlanDesign.selectedSurface,
                            ATHLTHPlanDesign.canvas,
                            ATHLTHPlanDesign.selectedSurface
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    if let picture = previewExerciseImage {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFill()
                            .frame(width: bounds.size.width,
                                   height: bounds.size.height)
                            .clipped()
                    } else if usesInterval {
                        ATHLTHCompoundArtwork(blocks: intervalBlocks,
                            symbol: activityCategory.systemImage, size: 82)
                            .offset(x: bounds.size.width * 0.21, y: -8)
                    } else {
                        Image(systemName: activityCategory.systemImage)
                            .font(.system(size: 83, weight: .ultraLight))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk.opacity(0.12))
                            .offset(x: bounds.size.width * 0.21, y: -8)
                    }
                    LinearGradient(
                        colors: [
                            Color.black.opacity(previewExerciseImage == nil ? 0 : 0.06),
                            Color.black.opacity(previewExerciseImage == nil ? 0 : 0.67)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "EXERCISE PREVIEW", norwegian: "FORHÅNDSVISNING"
                    ))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.8)
                    Spacer(minLength: 0)
                    Label(visibility.title, systemImage: visibility.iconName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(.regularMaterial,
                                    in: Capsule())
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                Spacer(minLength: 2)
                Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? ATHLTHLocalization.choose(
                         english: "Name your exercise",
                         norwegian: "Navn på øvelsen"
                       )
                     : name)
                    .font(.system(size: 23, weight: .semibold, design: .serif))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 7) {
                    if let firstPrimaryMuscle {
                        ATHLTHMuscleGroupIcon(
                            group: firstPrimaryMuscle, size: 25,
                            tint: previewExerciseImage == nil
                                ? ATHLTHPlanDesign.accentInk : Color.white
                        )
                    } else {
                        Image(systemName: "figure.arms.open")
                            .frame(width: 23)
                    }
                    Text(firstPrimaryMuscle?.title ?? ATHLTHLocalization.choose(
                        english: "Choose a primary muscle",
                        norwegian: "Velg hovedmuskelgruppe"
                    ))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                }
            }
            .foregroundStyle(
                previewExerciseImage == nil
                    ? ATHLTHPlanDesign.ink : Color.white
            )
            .padding(18)
        }
        .frame(height: 185)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.72),
                              lineWidth: 0.75)
        }
        .accessibilityIdentifier("exercise-studio-preview-card")
    }

    var body: some View {
        return NavigationStack {
            Form {
                Section {
                    exercisePreviewCard
                }
                .listRowInsets(EdgeInsets(top: 5, leading: 14, bottom: 6, trailing: 14))
                .listRowBackground(Color.clear)

                Section(ATHLTHLocalization.choose(
                    english: "Exercise", norwegian: "Øvelse"
                )) {
                    TextField(
                        ATHLTHLocalization.choose(english: "Name", norwegian: "Navn"),
                        text: $name
                    )
                    .onChange(of: name) { _, updated in
                        if updated.count > ATHLTHLibraryName.maximumCustomExerciseCharacters {
                            name = String(updated.prefix(
                                ATHLTHLibraryName.maximumCustomExerciseCharacters
                            ))
                        }
                    }
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Maximum 40 characters",
                            norwegian: "Maks 40 tegn"
                        ))
                        Spacer()
                        Text("\(name.count)/\(ATHLTHLibraryName.maximumCustomExerciseCharacters)")
                            .monospacedDigit()
                    }
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    PhotosPicker(
                        selection: $selectedPhoto,
                        matching: .images
                    ) {
                        Label(
                            ATHLTHLocalization.choose(
                                english: selectedImageData != nil || editing?.exercise.imageURL != nil
                                    ? "Change exercise image" : "Add exercise image",
                                norwegian: selectedImageData != nil || editing?.exercise.imageURL != nil
                                    ? "Endre øvelsesbilde" : "Legg til øvelsesbilde"
                            ),
                            systemImage: "photo.badge.plus"
                        )
                    }
                    .accessibilityIdentifier("exercise-studio-image-picker")

                    Picker(ATHLTHLocalization.choose(
                        english: "Activity", norwegian: "Aktivitet"
                    ), selection: $activityCategory) {
                        ForEach(ATHLTHExerciseActivity.allCases) { category in
                            Label(category.title, systemImage: category.systemImage)
                                .tag(category)
                        }
                    }

                    HStack(alignment: .top, spacing: 10) {
                        muscleSelectionRow(.primary, compact: true)
                        muscleSelectionRow(.secondary, compact: true)
                    }
                    .listRowInsets(EdgeInsets(
                        top: 7, leading: 12, bottom: 7, trailing: 12
                    ))
                    .accessibilityIdentifier("exercise-studio-muscles-side-by-side")

                    if canCreateInterval { exerciseFormatRow }
                    equipmentEditor
                    strengthLoadBasisEditor
                }

                if !ATHLTHAssessmentMethod.available(for: activityCategory).isEmpty {
                    Section {
                        ATHLTHAssessmentMethodPicker(
                            selection: $assessmentMethod,
                            available: ATHLTHAssessmentMethod.available(
                                for: activityCategory
                            )
                        )
                    }
                    .accessibilityIdentifier("exercise-studio-assessment-section")
                }

                Section(ATHLTHLocalization.choose(
                    english: "Instructions", norwegian: "Instruksjoner"
                )) {
                    TextField(
                        ATHLTHLocalization.choose(
                            english: "One instruction per line",
                            norwegian: "Én instruksjon per linje"
                        ),
                        text: $instructions,
                        axis: .vertical
                    )
                    .lineLimit(5...12)
                }

                Section(ATHLTHLocalization.choose(
                    english: "Demonstration", norwegian: "Demonstrasjon"
                )) {
                    Button {
                        showingVideoImporter = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Import demonstration video",
                                norwegian: "Importer demonstrasjonsvideo"
                            ),
                            systemImage: "video.badge.plus"
                        )
                    }
                    .disabled(isImportingVideo)

                    if isImportingVideo {
                        ProgressView(ATHLTHLocalization.choose(
                            english: "Copying video to ATHLTH…",
                            norwegian: "Kopierer video til ATHLTH…"
                        ))
                    }

                    if let previewVideoURL {
                        ATHLTHExerciseVideoPlayer(url: previewVideoURL)
                            .frame(height: 210)
                            .clipShape(RoundedRectangle(cornerRadius: 16))

                        Button(role: .destructive) {
                            ExerciseStudioVideoStorage.discardOwnedVideo(importedVideoURL)
                            importedVideoURL = nil
                            videoURLText = ""
                            removingExistingVideo = true
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Remove video",
                                    norwegian: "Fjern video"
                                ),
                                systemImage: "trash"
                            )
                        }
                    }

                    if let studioError {
                        Text(studioError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    TextField(
                        ATHLTHLocalization.choose(
                            english: "Direct video URL (optional)",
                            norwegian: "Direkte videolenke (valgfritt)"
                        ),
                        text: $videoURLText
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                    Text(ATHLTHLocalization.choose(
                        english: "Import an MP4, MOV or M4V (max 120 MB), or enter a direct HTTPS video URL. Imported videos stay on this device and are not included when you share a plan. Pictures follow your account. Only publish technique demonstrations you have reviewed.",
                        norwegian: "Importer MP4, MOV eller M4V (maks 120 MB), eller legg inn en direkte HTTPS-lenke. Importerte videoer lagres kun på denne enheten og følger ikke med delte planer. Bilder følger kontoen din. Kontroller teknikken før du deler en demonstrasjon."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Section(ATHLTHLocalization.choose(
                    english: "Visibility", norwegian: "Synlighet"
                )) {
                    HStack(spacing: 8) {
                        ForEach(ATHLTHExerciseVisibility.allCases) { option in
                            Button {
                                visibility = option
                            } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: option.iconName)
                                        .font(.system(size: 18))
                                    Text(option.title)
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(
                                    visibility == option
                                        ? Color.white : ATHLTHPlanDesign.accentInk
                                )
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .background(
                                    visibility == option
                                        ? ATHLTHPlanDesign.accentInk
                                        : ATHLTHPlanDesign.selectedSurface,
                                    in: RoundedRectangle(cornerRadius: 13)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled((editing?.exercise.sharedSourceExerciseID != nil || usesInterval) &&
                                      option != .privateOnly)
                            .accessibilityIdentifier(
                                "exercise-visibility-\(option.rawValue)"
                            )
                        }
                    }
                    Text(usesInterval ? ATHLTHLocalization.choose(english: "Created intervals are private in Mine.", norwegian: "Egne intervaller lagres privat under Mine.") : exerciseVisibilityExplanation)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    if editing?.exercise.sharedSourceExerciseID != nil {
                        Text(ATHLTHLocalization.choose(
                            english: "An exercise imported from another athlete remains private.",
                            norwegian: "En øvelse importert fra en annen utøver forblir privat."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .athlthBrandedForm()
            .navigationTitle(ATHLTHLocalization.choose(
                english: editing == nil ? "Exercise Studio" : "Edit exercise",
                norwegian: editing == nil ? "Øvelsesstudio" : "Rediger øvelse"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Save", norwegian: "Lagre"
                    )) {
                        saveExercise()
                    }
                    .disabled(
                        savingExercise ||
                        name
                            .trimmingCharacters(
                                in:
                                    .whitespacesAndNewlines
                            )
                            .isEmpty ||
                        primaryMuscles.isEmpty ||
                        isImportingVideo
                    )
                }
            }
            .sheet(item: $choosingMuscles) { role in
                muscleSelectionSheet(role)
            }
            .sheet(isPresented: $showingEquipmentPicker) {
                equipmentSelectionSheet
            }
            .sheet(isPresented: $showingIntervalEditor) {
                if let id = intervalEditorBlocks.first?.groupID {
                    ATHLTHIntervalGroupAdjustmentView(groupID: id, blocks: intervalEditorBlocks) { recipe in
                        intervalBlocks = recipe
                        visibility = .privateOnly
                    }
                    .environmentObject(library)
                }
            }
            .onChange(of: activityCategory) { _, category in
                if category != .running && category != .walking { intervalBlocks = [] }
            }
            .sheet(item: $friendShareDraft, onDismiss: { dismiss() }) { draft in
                ATHLTHShareSheet(draft: draft, friendsOnly: true)
            }
            .fileImporter(
                isPresented: $showingVideoImporter,
                allowedContentTypes: [.movie, .mpeg4Movie],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let selected = urls.first else { return }
                    Task {
                        isImportingVideo = true
                        defer { isImportingVideo = false }
                        do {
                            let imported = try await Task.detached(priority: .userInitiated) {
                                try ExerciseStudioVideoStorage.importVideo(from: selected)
                            }.value
                            ExerciseStudioVideoStorage.discardOwnedVideo(importedVideoURL)
                            importedVideoURL = imported
                            removingExistingVideo = false
                            videoURLText = ""
                            studioError = nil
                        } catch {
                            studioError = error.localizedDescription
                        }
                    }
                case .failure(let error):
                    studioError = error.localizedDescription
                }
            }
            .onDisappear {
                if !didSaveExercise {
                    ExerciseStudioVideoStorage.discardOwnedVideo(importedVideoURL)
                }
            }
            .onAppear {
                // Exercise artwork is decoded once per sheet rather than
                // reloading the local file while every TextField updates.
                guard renderedExerciseImage == nil,
                      let url = editing?.exercise.imageURL,
                      url.isFileURL else { return }
                renderedExerciseImage = UIImage(contentsOfFile: url.path)
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else {
                    selectedImageData = nil
                    if let url = editing?.exercise.imageURL, url.isFileURL {
                        renderedExerciseImage = UIImage(contentsOfFile: url.path)
                    } else {
                        renderedExerciseImage = nil
                    }
                    return
                }

                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    guard !Task.isCancelled else { return }
                    selectedImageData = data
                    renderedExerciseImage = data.flatMap(UIImage.init(data:))
                }
            }
        }
    }

    private func saveExercise() {
        guard !savingExercise else { return }
        Task { await saveExerciseWithVisibility() }
    }

    @MainActor
    private func saveExerciseWithVisibility() async {
        savingExercise = true
        defer { savingExercise = false }
        studioError = nil

        do {
            let savedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !savedName.isEmpty,
                  savedName.count <= ATHLTHLibraryName.maximumCustomExerciseCharacters else {
                studioError = ATHLTHLocalization.choose(
                    english: "Enter an exercise name of up to 40 characters.",
                    norwegian: "Skriv et øvelsesnavn på maks 40 tegn."
                )
                return
            }
            guard !ATHLTHExerciseNamePolicy.collidesWithCatalog(
                savedName, library: library
            ) else {
                studioError = ATHLTHLocalization.choose(
                    english: "The name is reserved by the ATHLTH catalog.",
                    norwegian: "Navnet er allerede brukt i ATHLTH-biblioteket."
                )
                return
            }

            if usesInterval {
                let id = UUID()
                let imageURL = try selectedImageData.map {
                    try library.saveCustomImageData($0, exerciseID: id)
                }
                let metadata = ExerciseSnapshot(
                    libraryExerciseID: id, name: savedName,
                    instructions: splitLines(instructions),
                    assessmentMethod: assessmentMethod.flatMap {
                        ATHLTHAssessmentMethod.available(for: activityCategory).contains($0) ? $0 : nil
                    },
                    activityCategory: activityCategory,
                    primaryMuscles: selectedMuscleValues(primaryMuscles),
                    secondaryMuscles: selectedMuscleValues(secondaryMuscles),
                    equipment: resolvedEquipment, imageURL: imageURL,
                    videoURL: previewVideoURL)
                guard ATHLTHWorkoutMainSectionLibrary.saveCreatedInterval(metadata: metadata,
                    blocks: intervalBlocks, userID: session.profile.userID) else {
                    studioError = ATHLTHLocalization.choose(english: "Could not save the interval.",
                        norwegian: "Kunne ikke lagre intervallet. Kontroller oppsettet.")
                    return
                }
                didSaveExercise = true
                importedVideoURL = nil
                onSavedCompound?()
                dismiss()
                return
            }
            let scopedVisibility: ATHLTHExerciseVisibility =
                editing?.exercise.sharedSourceExerciseID == nil
                    ? visibility : .privateOnly
            let oldRecord = editing ??
                library.customExercises.first(where: {
                    $0.id == pendingPublicExerciseID
                })
            let previouslyShareable = oldRecord?.exercise.isVisibleOutsideOwnerLibrary == true
            // Never demote an old publicly listed exercise locally while
            // leaving the remotely visible copy behind. Private-only edits
            // without any previous sharing need no network request.
            if let oldRecord,
               scopedVisibility == .privateOnly,
               previouslyShareable {
                guard let published = await marketplace.publicationExists(oldRecord.id) else {
                    studioError = marketplace.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not check the current publication. Try again online.",
                            norwegian: "Kunne ikke kontrollere publiseringen. Prøv igjen med nett."
                        )
                    return
                }
                if published {
                    guard await marketplace.remove(
                        oldRecord.id, ownerID: session.profile.userID
                    ) else {
                        studioError = marketplace.errorMessage ??
                            ATHLTHLocalization.choose(
                                english: "Could not revoke public access.",
                                norwegian: "Kunne ikke trekke tilbake offentlig tilgang."
                            )
                        return
                    }
                }
            }

            let video = previewVideoURL
            let saved: ExerciseLibraryEntry
            if let oldRecord {
                var updated = oldRecord.exercise
                updated.name = savedName
                updated.instructions = splitLines(instructions)
                updated.primaryMuscles = selectedMuscleValues(primaryMuscles)
                updated.secondaryMuscles = selectedMuscleValues(secondaryMuscles)
                updated.equipment = resolvedEquipment
                updated.coachLoadBasis = activityCategory == .strength ? coachLoadBasis : nil
                updated.activityCategory = activityCategory
                updated.assessmentMethod = assessmentMethod.flatMap {
                    ATHLTHAssessmentMethod.available(for: activityCategory).contains($0)
                        ? $0 : nil
                }
                updated.visibility = scopedVisibility
                updated.isVisibleOutsideOwnerLibrary = scopedVisibility.shareable
                updated.videoURL = video
                if updated.originalCreatorID == nil &&
                   updated.sharedSourceExerciseID == nil {
                    updated.originalCreatorID = session.profile.userID
                    updated.originalExerciseID = updated.id
                    updated.originalCreatorUsername = session.profile.username
                }
                if let selectedImageData {
                    updated.imageURL = try library.updateCustomImageData(
                        selectedImageData, for: oldRecord.id
                    )
                }
                library.updateCustomExercise(updated)
                guard let stored = library.customExercises.first(where: {
                    $0.id == oldRecord.id
                }) else { return }
                saved = stored
            } else {
                saved = library.createCustomExercise(
                    ownerID: session.profile.userID,
                    name: savedName,
                    instructions: splitLines(instructions),
                    primaryMuscles: selectedMuscleValues(primaryMuscles),
                    secondaryMuscles: selectedMuscleValues(secondaryMuscles),
                    equipment: resolvedEquipment,
                    isVisibleOutsideOwnerLibrary: scopedVisibility.shareable,
                    imageData: selectedImageData,
                    videoURL: video,
                    creatorUsername: session.profile.username,
                    activityCategory: activityCategory,
                    assessmentMethod: assessmentMethod.flatMap {
                        ATHLTHAssessmentMethod.available(for: activityCategory).contains($0)
                            ? $0 : nil
                    },
                    visibility: scopedVisibility,
                    coachLoadBasis: activityCategory == .strength ? coachLoadBasis : nil
                )
            }

            if scopedVisibility.shareable {
                // Only the actual author's exercise metadata is published.
                // Image files and locally imported videos never travel.
                guard await marketplace.publish(
                    saved, library: library,
                    ownerID: session.profile.userID,
                    username: session.profile.username
                ) else {
                    pendingPublicExerciseID = saved.id
                    if let oldRecord,
                       oldRecord.exercise.resolvedVisibility.shareable {
                        // An existing public listing is still live when its
                        // replacement upload fails. Restore its matching
                        // local metadata instead of falsely marking it private.
                        library.updateCustomExercise(oldRecord.exercise)
                    } else {
                        // New publication failed: keep the local draft private.
                        var localCopy = saved.exercise
                        localCopy.visibility = .privateOnly
                        localCopy.isVisibleOutsideOwnerLibrary = false
                        library.updateCustomExercise(localCopy)
                    }
                    studioError = (marketplace.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not publish the exercise.",
                            norwegian: "Kunne ikke publisere øvelsen."
                        )) + ATHLTHLocalization.choose(
                            english: " The exercise is saved locally; try again.",
                            norwegian: " Øvelsen er lagret lokalt. Prøv igjen."
                        )
                    return
                }
            }

            onSaved?(saved)
            didSaveExercise = true
            importedVideoURL = nil
            pendingPublicExerciseID = nil

            if scopedVisibility == .friends {
                // Optional direct sharing remains a separate, recipient-scoped action.
                do {
                    friendShareDraft = try ATHLTHShareDraftFactory.exercise(
                        saved,
                        ownerID: session.profile.userID,
                        creatorUsername: session.profile.username,
                        savedExercises: library.customExercises
                    )
                } catch {
                    studioError = error.localizedDescription
                    dismiss()
                }
            } else {
                dismiss()
            }
        } catch {
            studioError = error.localizedDescription
        }
    }

    private func togglePrimary(
        _ group: ExerciseMuscleGroup
    ) {
        if primaryMuscles.contains(group) {
            primaryMuscles.remove(group)
        } else {
            primaryMuscles.insert(group)
            secondaryMuscles.remove(group)
        }
    }

    private func toggleSecondary(
        _ group: ExerciseMuscleGroup
    ) {
        guard !primaryMuscles.contains(group) else {
            return
        }

        if secondaryMuscles.contains(group) {
            secondaryMuscles.remove(group)
        } else {
            secondaryMuscles.insert(group)
        }
    }

    private func selectedMuscleValues(
        _ selection: Set<ExerciseMuscleGroup>
    ) -> [String] {
        ExerciseMuscleGroup
            .allCases
            .filter {
                selection.contains($0)
            }
            .map(\.rawValue)
    }

    private func muscleSelectionSummary(
        _ selection: Set<ExerciseMuscleGroup>,
        empty: String
    ) -> String {
        let values =
            ExerciseMuscleGroup
                .allCases
                .filter {
                    selection.contains($0)
                }
                .map(\.title)

        return values.isEmpty
            ? empty
            : values.joined(
                separator: " · "
            )
    }

    private var cleanVideoURL: URL? {
        let clean = videoURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let url = URL(string: clean),
              url.scheme?.lowercased() == "https",
              url.host != nil else { return nil }
        return url
    }

    private func splitLines(_ value: String) -> [String] {
        value
            .split(whereSeparator: \Character.isNewline)
            .map(String.init)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

struct ExerciseArtwork: View, Equatable {
    let entry: ExerciseLibraryEntry
    let size: CGFloat
    @Environment(\.displayScale) private var displayScale

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry.id == rhs.entry.id &&
        lhs.entry.source == rhs.entry.source &&
        lhs.entry.sourceIdentifier == rhs.entry.sourceIdentifier &&
        lhs.entry.imageStartURL == rhs.entry.imageStartURL &&
        lhs.size == rhs.size
    }

    var body: some View {
        Group {
            if let slug = entry.sourceIdentifier,
               entry.source == .athlthCatalog,
               slug.hasPrefix("athlth-core-"), entry.imageStartURL == nil {
                // Distinct royalty-free local artwork for all 20 originals.
                ATHLTHOriginalCoreArtwork(slug: slug)
            } else if let url = entry.imageStartURL {
                if url.isFileURL {
                    ATHLTHLocalExerciseThumbnailView(
                        url: url,
                        size: size,
                        fallbackSymbol: entry.source == .custom
                            ? "person.crop.circle.badge.plus" : "dumbbell.fill"
                    )
                } else {
                    ATHLTHStorageImage(
                        url: url,
                        maxPixelSize: ATHLTHExerciseThumbnailSizing.pixels(
                            points: size, scale: displayScale),
                        offlineExerciseArtwork: true
                    ) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            fallback
                        }
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .background(ATHLTHPlanDesign.warmCanvas)
        .clipShape(RoundedRectangle(cornerRadius: min(size * 0.18, 20)))
    }

    private var fallback: some View {
        ExerciseMuscleGalleryTile.warmBeige
            .overlay {
                Image(
                    systemName: entry.source == .custom
                        ? "person.crop.circle.badge.plus"
                        : "dumbbell.fill"
                )
                .font(.system(size: size * 0.28))
                .foregroundStyle(ATHLTHTheme.accent)
            }
    }
}


/// Compact anatomy summary shared by the library and workout planning.
/// Renders the existing vector atlas; never downloads extra muscle imagery.
/// A third exercise-gallery image, using the same native vector muscle atlas
/// and activation data as the former full-width muscle diagram. It requires
/// no image download and remains crisp on Retina and larger displays.
struct ExerciseMuscleGalleryTile: View {
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let size: CGFloat

    // A warm neutral host for exercise phases and the anatomy tile.
    // The artwork itself remains unaltered and retains its own detail.
    static let warmBeige = Color(red: 0.96, green: 0.92, blue: 0.88)

    private var profile: StrengthMuscleProfile {
        ExerciseMuscleProfileFactory.profile(
            primary: primaryMuscles, secondary: secondaryMuscles
        )
    }

    var body: some View {
        VStack(spacing: 5) {
            Text(ATHLTHLocalization.choose(
                english: "Muscles used", norwegian: "Muskler i bruk"
            ))
            .font(.system(size: size > 200 ? 13 : 10, weight: .semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .lineLimit(1)

            HStack(alignment: .bottom, spacing: 6) {
                ForEach([true, false], id: \.self) { front in
                    VStack(spacing: 3) {
                        ATHLTHPremiumMuscleFigure(
                            profile: profile,
                            isFront: front,
                            activationTint: ATHLTHPlanDesign.accent
                        )
                        .frame(width: size * 0.36, height: size * 0.68)
                        Text(ATHLTHLocalization.choose(
                            english: front ? "Front" : "Back",
                            norwegian: front ? "Forside" : "Bakside"
                        ))
                        .font(.system(size: size > 200 ? 11 : 9, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(9)
        .frame(width: size, height: size)
        .background(Self.warmBeige,
                    in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Muscles used: front and back. Primary: " +
                primaryMuscles.joined(separator: ", ") + ". Secondary: " +
                secondaryMuscles.joined(separator: ", "),
            norwegian: "Muskler i bruk, forside og bakside. Primære: " +
                primaryMuscles.joined(separator: ", ") + ". Sekundære: " +
                secondaryMuscles.joined(separator: ", ")
        ))
    }
}

/// Shared mapping for the full atlas and the compact gallery illustration.
/// A secondary region overlapping a primary muscle must remain primary.
enum ExerciseMuscleProfileFactory {
    static func profile(
        primary: [String], secondary: [String]
    ) -> StrengthMuscleProfile {
        let main = Set(primary.flatMap { StrengthMuscleResolver.regions(for: $0) })
        let assist = Set(secondary.flatMap { StrengthMuscleResolver.regions(for: $0) })
            .subtracting(main)
        return StrengthMuscleProfile(
            activations: main.union(assist).map {
                StrengthMuscleActivation(
                    region: $0, score: main.contains($0) ? 1 : 0.45
                )
            },
            primaryRegions: main,
            secondaryRegions: assist
        )
    }
}

struct ExerciseMuscleOverview: View {
    @EnvironmentObject private var library: ExerciseLibraryStore

    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    var showsAnatomy: Bool = true

    private var primaryRegions: Set<StrengthMuscleRegion> {
        Set(primaryMuscles.flatMap { StrengthMuscleResolver.regions(for: $0) })
    }

    private var secondaryRegions: Set<StrengthMuscleRegion> {
        Set(secondaryMuscles.flatMap { StrengthMuscleResolver.regions(for: $0) })
            .subtracting(primaryRegions)
    }

    private var profile: StrengthMuscleProfile {
        ExerciseMuscleProfileFactory.profile(
            primary: primaryMuscles, secondary: secondaryMuscles
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsAnatomy &&
                (!primaryRegions.isEmpty || !secondaryRegions.isEmpty) {
                HStack(spacing: 18) {
                    ForEach([true, false], id: \.self) { isFront in
                        VStack(spacing: 5) {
                            ATHLTHPremiumMuscleFigure(
                                profile: profile,
                                isFront: isFront,
                                activationTint: ATHLTHPlanDesign.accent
                            )
                            .frame(width: 82, height: 148)
                            Text(ATHLTHLocalization.choose(
                                english: isFront ? "Front" : "Back",
                                norwegian: isFront ? "Forside" : "Bakside"
                            ))
                            .font(.caption2)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(
                    ATHLTHPlanDesign.selectedSurface.opacity(0.42),
                    in: RoundedRectangle(cornerRadius: 16)
                )
            }
            if !primaryMuscles.isEmpty {
                muscleList(
                    primaryMuscles,
                    title: ATHLTHLocalization.choose(
                        english: "Primary", norwegian: "Primære"
                    ),
                    emphasized: true
                )
            }
            if !secondaryMuscles.isEmpty {
                muscleList(
                    secondaryMuscles,
                    title: ATHLTHLocalization.choose(
                        english: "Supporting", norwegian: "Sekundære"
                    ),
                    emphasized: false
                )
            }
        }
    }

    private func muscleList(
        _ muscles: [String], title: String, emphasized: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(Array(Set(muscles)).sorted(), id: \.self) {
                        muscleChip($0, emphasized: emphasized)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(Set(muscles)).sorted(), id: \.self) {
                        muscleChip($0, emphasized: emphasized)
                    }
                }
            }
        }
    }

    private func muscleChip(_ muscle: String, emphasized: Bool) -> some View {
        Text(library.localizedBodyPartTitle(muscle))
            .font(.caption.weight(emphasized ? .semibold : .regular))
            .foregroundStyle(
                emphasized ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk
            )
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                emphasized
                    ? ATHLTHPlanDesign.selectedSurface
                    : ATHLTHPlanDesign.outline.opacity(0.30),
                in: Capsule()
            )
    }
}


/// Own the player for the visible video's lifetime rather than constructing
/// AVPlayer/AVPlayerItem in body on every translation or store update.
private struct ATHLTHExerciseVideoPlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    @State private var loadedURL: URL?

    var body: some View {
        Group {
            if let player, loadedURL == url {
                VideoPlayer(player: player)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: url) {
            guard !Task.isCancelled else { return }
            if loadedURL != url || player == nil {
                player?.pause()
                player = AVPlayer(url: url)
                loadedURL = url
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
            loadedURL = nil
        }
    }
}

private extension ExerciseLibraryEntry {
    /// Free strength training is an open session for the whole body, not an
    /// abdominal exercise with equipment. Filtering still uses the catalog.
    var isOpenStrength: Bool { sourceIdentifier == "athlth-native-free-strength-training" }
    var shownBodyPart: String? { isOpenStrength ? "Full body" : bodyPart }
}
