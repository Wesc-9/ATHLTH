import SwiftUI
import UIKit

/// One browser for full main-section exercises: public curated prescriptions
/// and explicitly saved private exercises, not automatic workout snapshots.
struct ATHLTHCompoundExerciseLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @ObservedObject private var catalog = WorkoutTemplateCatalogStore.shared

    var runningOnly = false
    var walkingOnly = false
    var insertionPhase: WorkoutPhaseKind = .main
    var onSelect: (([WorkoutTemplateBlock]) -> Void)? = nil

    @State private var records: [ATHLTHCompoundExercise] = []
    @State private var savedSectionIDs: Set<UUID> = []
    @State private var query = ""
    @State private var selectedCategory: ATHLTHCompoundExercise.Category? = nil
    @State private var selection = 0

    private var displayed: [ATHLTHCompoundExercise] {
        let favoriteIDs = Set(favorites.favorites.lazy
            .filter { $0.itemType == .exercise }.map(\.itemID))
        return records.filter { entry in
            (!runningOnly || entry.isRunning) && (!walkingOnly || entry.isWalking) &&
            (selectedCategory == nil || entry.category == selectedCategory) &&
            (selection == 0 && !entry.isPersonal ||
             selection == 1 && entry.isPersonal ||
             selection == 2 && favoriteIDs.contains(entry.id)) &&
            (query.isEmpty ||
             entry.title.localizedStandardContains(query) ||
             entry.category.title.localizedStandardContains(query) ||
             entry.detail.localizedStandardContains(query))
        }
    }

    private var categories: [ATHLTHCompoundExercise.Category] {
        if runningOnly {
            return [.intervals, .threshold, .hills, .fartlek, .running]
        }
        if walkingOnly { return [.intervals, .running] }
        return ATHLTHCompoundExercise.Category.allCases.filter { $0 != .strength && $0 != .hybrid && $0 != .other }
    }

    private func refresh() {
        let mySections = ATHLTHWorkoutMainSectionLibrary.explicitExercises(
            userID: session.profile.userID
        )
        savedSectionIDs = Set(mySections.map(\.id))
        // Build once on source revisions rather than hashing every exercise
        // on each search keystroke and SwiftUI view publication.
        records = ATHLTHCompoundExerciseCatalog.build(
            running: RunningWorkoutLibraryStore.builtInTemplates,
            workoutCatalog: catalog.entries,
            saved: mySections
        )
    }

    private func removeSavedSection(_ item: ATHLTHCompoundExercise) {
        let owned = item.sourceIDs.filter(savedSectionIDs.contains)
        for id in owned {
            // This only removes cached main-section entries. It never
            // deletes the original workout or the athlete's recordings.
            ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(
                id, userID: session.profile.userID
            )
        }
        refresh()
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker(ATHLTHLocalization.choose(
                english: "Source", norwegian: "Kilde"
            ), selection: $selection) {
                Text(ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")).tag(0)
                Text(ATHLTHLocalization.choose(english: "Mine", norwegian: "Mine")).tag(1)
                Text(ATHLTHLocalization.choose(english: "Favorites", norwegian: "Favoritter")).tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .accessibilityIdentifier("compound-exercises-source-tabs")

            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(
                    ATHLTHLocalization.choose(
                        english: "Search workouts and interval exercises",
                        norwegian: "Søk etter intervaller og hoveddeler"
                    ),
                    text: $query
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
            .padding(12)
            .background(ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
            .padding(.top, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryChip(nil, ATHLTHLocalization.choose(
                        english: "All", norwegian: "Alle"
                    ))
                    ForEach(categories) { category in
                        categoryChip(category, category.title)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 11)

            if displayed.isEmpty {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(
                        english: "No matching main exercises",
                        norwegian: "Ingen passende hovedøvelser"
                    ),
                    systemImage: "figure.run",
                    description: Text(ATHLTHLocalization.choose(
                        english: "Try another category, or explicitly save a main exercise from its detail page.",
                        norwegian: "Prøv en annen kategori, eller velg å lagre en hovedøvelse fra detaljsiden."
                    ))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(displayed) { item in
                            NavigationLink {
                                ATHLTHCompoundExerciseDetailView(
                                    exercise: item,
                                    insertionPhase: insertionPhase,
                                    onSelect: onSelect
                                )
                            } label: {
                                HStack(spacing: 13) {
                                    ATHLTHCompoundArtwork(blocks: item.blocks, symbol: item.category == .strength ? "dumbbell" : (item.isWalking ? "figure.walk" : "figure.run"), size: 68, singlePreview: true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text(item.category.title)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(item.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(item.libraryDifficultyTitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .athlthExerciseLibraryRowChrome(isWorkoutPicker: onSelect != nil)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if item.isPersonal &&
                                    item.sourceIDs.contains(where: savedSectionIDs.contains) {
                                    Button(role: .destructive) {
                                        removeSavedSection(item)
                                    } label: {
                                        Label(ATHLTHLocalization.choose(
                                            english: "Remove saved main section",
                                            norwegian: "Fjern lagret hoveddel"
                                        ), systemImage: "trash")
                                    }
                                }
                            }
                            .accessibilityIdentifier("compound-exercise-" + item.id)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Running and main exercises", norwegian: "Løping og hovedøvelser"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onChange(of: catalog.entries) { _, _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { notification in
            if notification.object as? UUID == session.profile.userID { refresh() }
        }
        .onChange(of: session.profile.userID) { _, _ in refresh() }
        .task { await catalog.refresh() }
    }

    private func categoryChip(
        _ category: ATHLTHCompoundExercise.Category?, _ title: String
    ) -> some View {
        Button {
            selectedCategory = ATHLTHLibraryFilterLayout.toggled(selectedCategory, category, all: nil)
        } label: {
            Text(title)
                .athlthLibraryFilterChrome(selected: selectedCategory == category)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedCategory == category ? [.isSelected] : [])
    }
}

/// Full prescription before insertion: no warm-up/cool-down duplication.
/// Use the library entry for each role once, independently of the round count.
struct ATHLTHCompoundArtwork: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let blocks: [WorkoutTemplateBlock]
    let symbol: String
    let size: CGFloat
    var singlePreview = false

    static func previewRoles(in blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        if let effort = blocks.first(where: { $0.kind == .run && !$0.isRestOrActiveRecovery }) {
            return [effort]
        }
        if let exercise = blocks.first(where: { $0.kind == .exercise && !$0.isRestOrActiveRecovery }) {
            return [exercise]
        }
        return []
    }

    static func roles(in blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        guard blocks.contains(where: \.isRestOrActiveRecovery),
              let effort = blocks.first(where: { $0.kind == .run && !$0.isActiveRecovery })
        else { return [] }
        return [effort, blocks.first(where: \.isActiveRecovery)].compactMap { $0 }
    }

    var body: some View {
        let roles = singlePreview ? Self.previewRoles(in: blocks) : Self.roles(in: blocks)
        HStack(spacing: 2) {
            if roles.isEmpty {
                Image(systemName: symbol)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: size, height: size)
            } else {
                ForEach(roles.indices, id: \.self) { index in
                    let block = roles[index]
                    let choice = ATHLTHIntervalCardioExercise(block: block)
                    referenceArtwork(block, choice: choice, side: size)
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func referenceArtwork(_ block: WorkoutTemplateBlock,
                                     choice: ATHLTHIntervalCardioExercise, side: CGFloat) -> some View {
        let reference: WorkoutTemplateBlock = {
            var copy = block
            if copy.kind == .run && copy.exerciseSlug == nil && copy.exerciseID == nil && copy.exerciseSnapshot == nil {
                copy.exerciseSlug = choice.slug
            }
            return copy
        }()
        if let entry = library.entryForWorkoutArtwork(reference) {
            ExerciseArtwork(entry: entry, size: side).equatable()
        } else {
            Image(systemName: block.kind == .run ? choice.cardioChoice.symbol(walking: choice.walking) : symbol)
                .frame(width: side, height: side)
        }
    }
}

struct ATHLTHCompoundExerciseDetailView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var library: ExerciseLibraryStore
    @Environment(\.dismiss) private var dismiss

    let exercise: ATHLTHCompoundExercise
    var insertionPhase: WorkoutPhaseKind = .main
    var onSelect: (([WorkoutTemplateBlock]) -> Void)? = nil

    var selectionDisabled = false

    @State private var savedPersonalCopy = false
    @State private var intervalDraft: [WorkoutTemplateBlock]? = nil
    @State private var editInterval: UUID? = nil
    @State private var editRecoveryFirst = false
    @State private var showingFullIntervalSequence = false
    @State private var individualStep: WorkoutTemplateBlock? = nil
    @State private var hasIntervalChanges = false

    private var displayBlocks: [WorkoutTemplateBlock] { intervalDraft ?? exercise.blocks }
    private var editableIntervalID: UUID? {
        guard let id = intervalDraft?.first?.groupID,
              intervalDraft?.allSatisfy({ $0.groupID == id }) == true,
              ATHLTHIntervalRecipeEditing.summary(for: id, in: displayBlocks) != nil else { return nil }
        return id
    }

    private func prepareIntervalDraft() {
        guard intervalDraft == nil, exercise.isRunning || exercise.isWalking,
              (exercise.blocks.contains(where: \.isRestOrActiveRecovery) || exercise.studioMetadata != nil) else { return }
        var prepared = exercise.blocksForReuse(in: insertionPhase)
        // Native compact repeat recipes use the same explicit-step editor.
        // Only expand an entire valid interval group, retaining every step.
        if let id = prepared.first?.groupID,
           prepared.allSatisfy({ $0.groupID == id && $0.groupKind == .intervals }),
           (prepared.first?.groupRounds ?? 1) > 1,
           let expanded = ATHLTHIntervalGroupEditing.individualSteps(
                in: prepared, groupID: id, keepingEditableGroup: true) {
            prepared = expanded
        }
        guard let id = prepared.first?.groupID,
              prepared.allSatisfy({ $0.groupID == id }),
              ATHLTHIntervalRecipeEditing.summary(for: id, in: prepared) != nil else { return }
        intervalDraft = ATHLTHIntervalCardioExercise.bindingMissingReferences(
            prepared, entries: library.allExercises)
    }
    @State private var measuredIntervalResults: [ATHLTHCompoundExerciseProgress.Result] = []
    @State private var fourByFourResults: [ATHLTHFourByFourRecords.Result] = []

    private func reloadHistory() {
        savedPersonalCopy = ATHLTHWorkoutMainSectionLibrary.explicitExercises(
            userID: session.profile.userID
        ).contains { $0.originCompoundExerciseID == exercise.id }
        guard exercise.isRunning else {
            measuredIntervalResults = []
            fourByFourResults = []
            return
        }
        let history = ATHLTHRunningPerformanceHistory.load(userID: session.profile.userID)
        measuredIntervalResults = ATHLTHCompoundExerciseProgress.results(for: exercise, completed: history)
        if exercise.familyID == "athlth:running:interval:4x4",
           let recovery = ATHLTHCompoundExerciseCatalog.fourByFourRecovery(exercise.blocks) {
            fourByFourResults = ATHLTHFourByFourRecords.records(history).filter { $0.recoverySeconds == recovery }
        } else {
            fourByFourResults = []
        }
    }

    /// Show the exercise's intended effort zones, never the easy recovery
    /// as its primary intensity. Legacy 4×4 recipes get protocol guidance.
    private var exerciseZoneText: String? {
        let efforts = exercise.blocks.filter {
            $0.kind == .run && !$0.isRestOrActiveRecovery
        }
        let range = ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(
            for: efforts.isEmpty ? exercise.blocks : efforts
        )
        let prefix = ATHLTHLocalization.isNorwegian ? "S" : "Z"
        if let range {
            return range.lowerBound == range.upperBound
                ? "\(prefix)\(range.lowerBound)"
                : "\(prefix)\(range.lowerBound)–\(prefix)\(range.upperBound)"
        }
        return exercise.familyID == "athlth:running:interval:4x4"
            ? "\(prefix)4–\(prefix)5" : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                // Reuse the same premium workout identity card as the
                // planned-session editor instead of an unframed text header.
                ATHLTHWorkoutDetailsCard(
                    activityTitle: exercise.title,
                    symbol: exercise.isWalking ? "figure.walk" : (exercise.isRunning ? "figure.run" : "dumbbell"),
                    showsTimingLabel: false
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Label(exercise.category.title,
                                  systemImage: "square.stack.3d.up")
                            if let exerciseZoneText {
                                Label(exerciseZoneText, systemImage: "heart")
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                        if let url = exercise.studioMetadata?.imageURL,
                           let image = UIImage(contentsOfFile: url.path) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else if !ATHLTHCompoundArtwork.roles(in: displayBlocks).isEmpty {
                            ATHLTHCompoundArtwork(blocks: displayBlocks, symbol: "figure.run", size: 76)
                        }
                        Text(exercise.detail)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ATHLTHWorkoutIntensityOverviewView(blocks: displayBlocks, title: exercise.title)
                    }
                }
                .accessibilityIdentifier("athlth-compound-exercise-hero")

                if exercise.isRunning { runningGuidanceCard }
                if let metadata = exercise.studioMetadata {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(metadata.instructions.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.subheadline)
                        }
                        if !metadata.primaryMuscles.isEmpty {
                            Label(metadata.primaryMuscles.joined(separator: ", "), systemImage: "figure.arms.open")
                        }
                        if let secondary = metadata.secondaryMuscles, !secondary.isEmpty {
                            Text(secondary.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                        if !metadata.equipment.isEmpty {
                            Label(metadata.equipment.joined(separator: ", "), systemImage: "dumbbell")
                        }
                        if let url = metadata.videoURL {
                            Link(ATHLTHLocalization.choose(english: "Exercise video", norwegian: "Øvelsesvideo"), destination: url)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .athlthPlanCard(radius: 19)
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "list.number")
                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                        Text(ATHLTHLocalization.choose(
                            english: "Main section", norwegian: "Hoveddel"
                        ))
                        .font(.headline.weight(.semibold))
                    }
                    if let group = editableIntervalID,
                       let summary = ATHLTHIntervalRecipeEditing.summary(for: group, in: displayBlocks) {
                        compactIntervalCard(group: group, summary: summary)
                    } else {
                    ForEach(Array(exercise.blocks.enumerated()), id: \.offset) { index, step in
                        NavigationLink {
                            ScrollView {
                                ATHLTHWorkoutStepDetails(
                                    block: step, displayTitle: step.title,
                                    maximumHeartRateBPM: nil, suggestion: nil,
                                    recipe: exercise.blocks
                                )
                            }
                            .navigationTitle(ATHLTHLocalization.choose(english: "Step details", norwegian: "Deløkt"))
                        } label: {
                        HStack(spacing: 11) {
                            Image(systemName: step.isRestOrActiveRecovery
                                  ? "pause.fill" : step.kind.systemImage)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                                .frame(width: 38, height: 38)
                                .background(ATHLTHAdvancedWorkoutPalette.paper,
                                            in: RoundedRectangle(cornerRadius: 11))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHAdvancedWorkoutPalette.ink)
                                Text(stepSummary(step))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                            }
                            Spacer(minLength: 4)
                            Text("\(index + 1)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ATHLTHAdvancedWorkoutPalette.paleGold.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                    }
                    }
                }
                .padding(15)
                .athlthPlanCard(radius: 20)

                if exercise.familyID == "athlth:running:interval:4x4" {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(ATHLTHLocalization.choose(
                            english: "My 4×4 results", norwegian: "Mine 4×4-resultater"
                        ))
                        .font(.headline)
                        if let best = fourByFourResults.first {
                            Text(String(format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), best.averageSpeedKmh))
                                .font(.title2.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "Best comparable work-effort speed · \(fourByFourResults.count) completed",
                                norwegian: "Beste sammenlignbare dragfart · \(fourByFourResults.count) fullførte"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                        } else {
                            Text(ATHLTHLocalization.choose(
                                english: "No completed, comparable 4×4 attempts recorded yet.",
                                norwegian: "Ingen registrerte, sammenlignbare 4×4-forsøk ennå."
                            ))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                        }
                    }
                    .padding(16)
                    .athlthPlanCard(radius: 19)
                }
                if exercise.isRunning {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(ATHLTHLocalization.choose(
                            english: "My running exercise history",
                            norwegian: "Min løpshistorikk"
                        ))
                        .font(.headline)
                        if let best = ATHLTHCompoundExerciseProgress.bestMeasured(
                            measuredIntervalResults
                        ) {
                            Text(String(format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), best.averageWorkSpeedKmh))
                                .font(.title2.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "Best recorded effort speed",
                                norwegian: "Beste målte dragfart"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                        }
                        if let reported = ATHLTHCompoundExerciseProgress.bestReported(
                            measuredIntervalResults
                        ) {
                            Text(ATHLTHLocalization.choose(
                                english: "Reported treadmill result",
                                norwegian: "Oppgitt mølleresultat"
                            ) + " · " + String(
                                format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), reported.averageWorkSpeedKmh
                            ))
                            .font(.caption)
                        }
                        if !measuredIntervalResults.isEmpty {
                            Divider()
                            Text(ATHLTHLocalization.choose(english: "Latest attempts", norwegian: "Siste gjennomføringer"))
                                .font(.subheadline.weight(.semibold))
                            ForEach(Array(measuredIntervalResults.prefix(5))) { result in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(result.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.subheadline.weight(.medium))
                                        Text(result.reported
                                             ? ATHLTHLocalization.choose(english: "Reported", norwegian: "Manuelt oppgitt")
                                             : result.source)
                                            .font(.caption2)
                                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                                    }
                                    Spacer()
                                    Text(String(format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), result.averageWorkSpeedKmh))
                                        .font(.subheadline.monospacedDigit())
                                }
                            }
                        }
                        Text(ATHLTHLocalization.choose(
                            english: "\(measuredIntervalResults.count) comparable completed attempts",
                            norwegian: "\(measuredIntervalResults.count) sammenlignbare fullførte forsøk"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                    }
                    .padding(16)
                    .athlthPlanCard(radius: 19)
                }
                if session.signedIn, onSelect == nil,
                   (!exercise.isPersonal || hasIntervalChanges) {
                    Button {
                        if hasIntervalChanges, let draft = intervalDraft {
                            savedPersonalCopy = ATHLTHWorkoutMainSectionLibrary.saveEditedExerciseCopy(
                                exercise, blocks: draft, userID: session.profile.userID
                            )
                            if savedPersonalCopy { hasIntervalChanges = false }
                        } else {
                            savedPersonalCopy = ATHLTHWorkoutMainSectionLibrary.saveExerciseCopy(
                                exercise, userID: session.profile.userID
                            )
                        }
                    } label: {
                        Label(hasIntervalChanges
                            ? ATHLTHLocalization.choose(english: "Save edited copy", norwegian: "Lagre tilpasset kopi")
                            : savedPersonalCopy
                                ? ATHLTHLocalization.choose(english: "Saved to Mine", norwegian: "Lagret i Mine")
                                : ATHLTHLocalization.choose(english: "Save as my exercise", norwegian: "Lagre som min øvelse"),
                            systemImage: savedPersonalCopy ? "checkmark.circle" : "plus.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(savedPersonalCopy && !hasIntervalChanges)
                }
                if exercise.isPersonal {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Only you can see this saved main exercise.",
                            norwegian: "Denne lagrede hovedøvelsen er kun synlig for deg."
                        ),
                        systemImage: "lock"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                }
            }
            .padding(16)
        }
        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.ink)
        .tint(ATHLTHAdvancedWorkoutPalette.accentInk)
        .background(ATHLTHAdvancedWorkoutPalette.canvas.ignoresSafeArea())
        .navigationTitle(exercise.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.profile.userID.uuidString + "|" + exercise.id) {
            prepareIntervalDraft()
            reloadHistory()
        }
        .sheet(isPresented: Binding(
            get: { editInterval != nil },
            set: { if !$0 { editInterval = nil } }
        )) {
            if let id = editInterval {
                ATHLTHIntervalGroupAdjustmentView(groupID: id, blocks: displayBlocks, initiallyShowRecovery: editRecoveryFirst) { updated in
                    if updated != displayBlocks {
                        intervalDraft = updated
                        hasIntervalChanges = true
                    }
                }
            }
        }
        .sheet(item: $individualStep) { step in
            ATHLTHIntervalIndividualStepEditor(step: step, recipe: displayBlocks) { updated in
                guard var draft = intervalDraft,
                      let index = draft.firstIndex(where: { $0.editorDragID == updated.editorDragID }),
                      draft[index] != updated else { return }
                draft[index] = updated
                intervalDraft = draft
                hasIntervalChanges = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { _ in
            reloadHistory()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                LibraryFavoriteButton(
                    kind: .exercise, itemID: exercise.id,
                    title: exercise.title,
                    subtitle: exercise.category.title + " · " + exercise.detail,
                    icon: "figure.run"
                )
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let onSelect {
                ATHLTHExerciseSelectionFooter(disabled: selectionDisabled) {
                    let reusable = exercise.blocksForReuse(in: insertionPhase, sourceBlocks: intervalDraft)
                    onSelect(ATHLTHIntervalCardioExercise.bindingMissingReferences(
                        reusable, entries: library.allExercises))
                    dismiss()
                }
            }
        }
        .environment(\.athlthAdvancedWorkoutColors, true)
    }

    private func compactIntervalCard(
        group: UUID, summary: ATHLTHIntervalRecipeEditing.Summary
    ) -> some View {
        let compact = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: displayBlocks)
        let efforts = displayBlocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }
        let recoveries = displayBlocks.filter(\.isRestOrActiveRecovery)
        let downhillTitle = ATHLTHLocalization.choose(english: "Downhill running", norwegian: "Løping i nedoverbakke")
        let returnTitle = ATHLTHLocalization.choose(english: "Walk back uphill", norwegian: "Gå tilbake opp bakken")
        let downhill = !efforts.isEmpty && efforts.allSatisfy {
            $0.title == downhillTitle && $0.cardioActivity == .running &&
            ($0.targetGradientPercent ?? 0) < 0
        }
        let walkingReturn = !recoveries.isEmpty && recoveries.allSatisfy {
            $0.title == returnTitle && $0.isActiveRecovery && $0.cardioActivity == .walking
        }
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                showingFullIntervalSequence.toggle()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "repeat")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                        .frame(width: 37, height: 37)
                        .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 11))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(compact.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.ink)
                        Text(ATHLTHLocalization.choose(
                            english: "\(summary.rounds) efforts · \(summary.recoveryCount) recoveries",
                            norwegian: "\(summary.rounds) drag · \(summary.recoveryCount) pauser"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: showingFullIntervalSequence ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-library-interval-full-sequence")
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Show or hide every effort and recovery",
                norwegian: "Vis eller skjul alle drag og pauser"
            ))

            ATHLTHCompactIntervalRows(
                compact: compact,
                onEffort: { editRecoveryFirst = false; editInterval = group },
                onRecovery: { editRecoveryFirst = true; editInterval = group },
                effortTitleOverride: downhill ? downhillTitle : nil,
                recoveryTitleOverride: walkingReturn ? returnTitle : nil
            )

            Label(
                ATHLTHStudioPhaseRenderRows.GroupExplanation.interval(summary),
                systemImage: "info.circle"
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.planGoldInk)
            .fixedSize(horizontal: false, vertical: true)
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 10))

            if showingFullIntervalSequence {
                ATHLTHIntervalStepTable(blocks: displayBlocks) { step in
                    individualStep = step
                }
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(ATHLTHAdvancedWorkoutPalette.groupSurface)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(ATHLTHAdvancedWorkoutPalette.paleGold.opacity(0.35))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(ATHLTHAdvancedWorkoutPalette.gold.opacity(0.65), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var runningGuidanceCard: some View {
        let guidance = runningGuidance
        return VStack(alignment: .leading, spacing: 12) {
            Text(ATHLTHLocalization.choose(english: "Training effect", norwegian: "Treningseffekt"))
                .font(.headline)
            Text(guidance.effect)
            guidanceMetric(guidance.intensity, symbol: "gauge.with.dots.needle.50percent")
            guidanceMetric(runningDifficulty, symbol: "chart.bar.xaxis")
            guidanceMetric(exerciseZoneText ?? ATHLTHLocalization.choose(
                english: "Suggested: " + guidance.zone, norwegian: "Anbefalt: " + guidance.zone
            ), symbol: "heart")
            if let paceSeconds = ATHLTHCompoundExerciseProgress.latestMeasuredPace(measuredIntervalResults) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Last comparable measured pace",
                        norwegian: "Siste sammenlignbare målte tempo"
                    ) + " · " + String(format: "%d:%02d /km", paceSeconds / 60, paceSeconds % 60),
                    systemImage: "clock.arrow.circlepath"
                )
                Text(ATHLTHLocalization.choose(
                    english: "Historical reference only. Adjust to current readiness and follow prescribed targets.",
                    norwegian: "Historisk referanse, ikke et fartsmål. Tilpass til dagsform og følg angitte mål."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
            }
            if let bpm = measuredIntervalResults.first(where: {
                $0.sampledWorkHeartRateBPM != nil
            })?.sampledWorkHeartRateBPM {
                Label(ATHLTHLocalization.choose(
                    english: "Previous sampled effort heart rate",
                    norwegian: "Tidligere målt dragpuls"
                ) + " · " + String(format: "%.0f bpm", bpm), systemImage: "heart")
                Text(ATHLTHLocalization.choose(
                    english: "Historical sample average, not a target heart rate.",
                    norwegian: "Historisk snitt av pulsmålinger, ikke et pulsmål."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
            }
            Text(ATHLTHLocalization.choose(english: "How to perform", norwegian: "Slik gjennomfører du"))
                .font(.headline)
            guidanceStep(1, ATHLTHLocalization.choose(
                english: "Warm up gradually before the main section.",
                norwegian: "Varm opp gradvis før hoveddelen."
            ))
            guidanceStep(2, guidance.execution + " " + runningPrescription)

            if exercise.blocks.contains(where: { $0.isRestOrActiveRecovery }) {
                guidanceStep(3, ATHLTHLocalization.choose(
                    english: "Follow the prescribed recovery. Walk or jog gently during active recovery; stop during stationary rest.",
                    norwegian: "Følg angitt pause. Gå eller jogg rolig ved aktiv pause; stå i ro ved stillestående pause."
                ))
            }
            guidanceStep(exercise.blocks.contains(where: { $0.isRestOrActiveRecovery }) ? 4 : 3,
                ATHLTHLocalization.choose(english: "Cool down gently after the main section.", norwegian: "Avslutt med rolig nedjogging etter hoveddelen."))
            Text(ATHLTHLocalization.choose(english: "Technique and common mistakes", norwegian: "Teknikk og vanlige feil"))
                .font(.headline)
            Text(guidance.tip)
            Text(ATHLTHLocalization.choose(
                english: "Suggested zones and effort are guidance, not personal targets. Follow any prescribed pace and intensity in the steps below.",
                norwegian: "Anbefalte soner og anstrengelse er veiledende, ikke personlige mål. Følg eventuell angitt fart og intensitet i stegene under."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHAdvancedWorkoutPalette.secondary)
        }
        .font(.subheadline)
        .foregroundStyle(ATHLTHAdvancedWorkoutPalette.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .athlthPlanCard(radius: 20)
        .accessibilityIdentifier("athlth-running-exercise-instructions")
    }

    private var runningDifficulty: String {
        switch exercise.libraryDifficulty {
        case .adaptive:
            return ATHLTHLocalization.choose(english: "Level: depends on pace and duration", norwegian: "Nivå: avhenger av fart og varighet")
        case .intermediateToAdvanced, .advanced:
            return ATHLTHLocalization.choose(english: "Suggested level: ", norwegian: "Veiledende nivå: ") + exercise.libraryDifficultyTitle
        }
    }

    private var runningPrescription: String {
        let efforts = exercise.blocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }
        let recoveries = exercise.blocks.filter(\.isRestOrActiveRecovery)
        let no = ATHLTHLocalization.isNorwegian
        guard let first = efforts.first else { return "" }
        let firstSummary = stepSummary(first)
        let uniform = efforts.allSatisfy {
            $0.durationSeconds == first.durationSeconds &&
            $0.distanceMeters == first.distanceMeters &&
            $0.repetitions == first.repetitions &&
            $0.targetHeartRateZone == first.targetHeartRateZone &&
            $0.targetPaceSecondsPerKilometer == first.targetPaceSecondsPerKilometer &&
            $0.treadmillInclinePercent == first.treadmillInclinePercent
        }
        var result = uniform && !firstSummary.isEmpty
            ? (no ? "Gjennomfør \(efforts.count) løpsdel(er): \(firstSummary)." : "Complete \(efforts.count) running segment(s): \(firstSummary).")
            : (no ? "Følg de \(efforts.count) løpsdelene i rekkefølgen under." : "Follow the \(efforts.count) running segments in the order below.")
        if !recoveries.isEmpty {
            result += no ? " Økten har \(recoveries.count) pauser." : " The session has \(recoveries.count) recovery segments."
        }
        return result
    }

    private func guidanceMetric(_ title: String, symbol: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                .frame(width: 29, height: 29)
                .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func guidanceStep(_ number: Int, _ instruction: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)").font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHAdvancedWorkoutPalette.accentInk)
                .frame(width: 25, height: 25)
                .background(ATHLTHTheme.planPaleGold, in: Circle())
            Text(instruction).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var runningGuidance: (effect: String, intensity: String, zone: String, execution: String, tip: String) {
        let no = ATHLTHLocalization.isNorwegian
        if exercise.familyID == "athlth:running:interval:4x4" {
            return (no ? "Aerob kapasitet og maksimalt oksygenopptak." : "Aerobic capacity and maximal oxygen uptake.",
                    no ? "Kontrollert hardt · RPE 7–9/10" : "Controlled hard · RPE 7–9/10",
                    no ? "S4–S5" : "Z4–Z5",
                    no ? "Løp fire drag på fire minutter. Øk innsatsen gradvis og hold en fart du kan gjenta på alle fire drag." : "Run four four-minute efforts. Build effort gradually and maintain a pace you can repeat across all four efforts.",
                    no ? "Ikke sprint i starten. Ved denne protokollen er omtrent 85–95 % av makspuls mot slutten av dragene en vanlig veiledning, ikke et individuelt krav." : "Do not sprint at the start. Around 85–95% of maximum heart rate toward the end of efforts is common protocol guidance, not an individual requirement.")
        }
        // Guidance classification is presentation-only; never change catalog identity or blocks.
        let name = exercise.title.lowercased()
        let guidanceCategory = exercise.category
        var resolvedCategory = guidanceCategory
        if name.contains("threshold") || name.contains("terskel") {
            resolvedCategory = .threshold
        } else if name.contains("hill") || name.contains("motbakke") || name.contains("bakkeintervall") {
            resolvedCategory = .hills
        } else if name.contains("fartlek") || name.contains("fartslek") {
            resolvedCategory = .fartlek
        } else {
            resolvedCategory = exercise.category
        }
        switch resolvedCategory {
        case .intervals:
            let efforts = exercise.blocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }
            if !efforts.isEmpty && efforts.allSatisfy({ ($0.durationSeconds ?? 0) > 0 && ($0.durationSeconds ?? 0) <= 90 }) {
                return (no ? "Fartskontroll og aerob kapasitet med korte drag." : "Speed control and aerobic capacity with short efforts.",
                        no ? "Raskt og kontrollert · RPE 7–9/10" : "Fast and controlled · RPE 7–9/10",
                        no ? "Puls kan ligge etter innsatsen" : "Heart rate may lag effort",
                        no ? "Øk farten kontrollert i hvert korte drag. Bruk pausene til å hente deg inn." : "Build speed smoothly in each short effort. Use recovery to regain control.",
                        no ? "Ikke jag pulsen eller sprint maksimalt på første drag." : "Do not chase heart rate or sprint all-out on the first effort.")
            }
            if !efforts.isEmpty && efforts.allSatisfy({ ($0.distanceMeters ?? 0) >= 400 }) {
                return (no ? "Fartsutholdenhet og jevn disponering over faste distanser." : "Speed endurance and consistent pacing over fixed distances.",
                        no ? "Kontrollert hardt · RPE 7–9/10" : "Controlled hard · RPE 7–9/10",
                        no ? "S4–S5 ved harde drag" : "Z4–Z5 for hard efforts",
                        no ? "Løp hver angitte distanse med jevn fart. Sammenlign dragene, ikke bare totaltempoet." : "Run each prescribed distance at a steady pace. Compare individual efforts rather than overall pace.",
                        no ? "Unngå å kompensere for et for raskt første drag med stadig saktere drag." : "Avoid compensating for an overly fast first effort with progressively slower efforts.")
            }
            return (no ? "Aerob kapasitet og utholdenhet ved høyere fart." : "Aerobic capacity and endurance at faster speeds.",
                    no ? "Kontrollert hardt · RPE 7–9/10" : "Controlled hard · RPE 7–9/10",
                    no ? "S4–S5 ved lengre harde drag" : "Z4–Z5 for longer hard efforts",
                    no ? "Følg angitt tid eller distanse for hvert drag. Hold jevn fart gjennom alle drag." : "Follow each prescribed duration or distance. Maintain a consistent pace across efforts.",
                    no ? "Unngå å åpne for hardt. Puls reagerer forsinket ved korte drag." : "Avoid starting too fast. Heart rate lags during short efforts.")
        case .threshold:
            return (no ? "Utholdenhet nær terskel." : "Endurance near threshold.",
                    no ? "Kontrollert krevende · RPE 6–8/10" : "Controlled challenging · RPE 6–8/10",
                    no ? "S3–S4" : "Z3–Z4",
                    no ? "Hold kontrollert, jevn fart i angitt tid eller distanse." : "Maintain a controlled, steady pace for the prescribed time or distance.",
                    no ? "Ikke gjør terskeløkten til en maksimal intervalløkt." : "Avoid turning threshold work into maximal intervals.")
        case .hills:
            return (no ? "Løpsstyrke og aerob kapasitet." : "Running strength and aerobic capacity.",
                    no ? "Tilpass innsatsen til bakken · RPE 6–9/10" : "Adapt effort to the hill · RPE 6–9/10",
                    no ? "S3–S5 avhengig av drag" : "Z3–Z5 depending on effort",
                    no ? "Bruk angitt stigning dersom den finnes. Løp med korte, kontrollerte steg." : "Use the prescribed incline when available. Run with short, controlled strides.",
                    no ? "Styr etter innsats fremfor flatmarkstempo." : "Use effort rather than flat-ground pace.")
        case .fartlek:
            return (no ? "Variert aerob utholdenhet og fartskontroll." : "Varied aerobic endurance and pace control.",
                    no ? "Varierende intensitet · RPE 3–8/10" : "Variable intensity · RPE 3–8/10",
                    no ? "S2–S4, avhengig av del" : "Z2–Z4 depending on segment",
                    no ? "Veksle mellom rolige og raskere deler som angitt." : "Alternate easy and faster segments as prescribed.",
                    no ? "La rolige deler være rolige." : "Keep easy segments easy.")
        default:
            return (no ? "Løpsutholdenhet tilpasset øktens mål." : "Running endurance suited to the session goal.",
                    no ? "Følg angitt intensitet" : "Follow prescribed intensity",
                    no ? "S1–S2 ved rolig løping" : "Z1–Z2 for easy running",
                    no ? "Følg angitt tid, distanse og intensitet." : "Follow the prescribed time, distance and intensity.",
                    no ? "Hold avslappede skuldre og tilpass tempo til dagsform." : "Relax your shoulders and adapt pace to readiness.")
        }
    }

    private func stepSummary(_ step: WorkoutTemplateBlock) -> String {
        var parts: [String] = []
        if step.isRestOrActiveRecovery {
            parts.append(step.isActiveRecovery
                ? ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause")
                : ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"))
        }
        if let duration = step.durationSeconds, duration > 0 {
            let seconds = Int(duration.rounded())
            parts.append(seconds.isMultiple(of: 60)
                ? "\(seconds / 60) min" : "\(seconds) s")
        }
        if let meters = step.distanceMeters, meters > 0 {
            parts.append(meters >= 1_000
                ? String(format: "%.1f km", meters / 1_000)
                : "\(Int(meters.rounded())) m")
        }
        if let repetitions = step.repetitions, repetitions > 1 {
            parts.append("\(repetitions) ×")
        }
        if let pace = step.targetPaceSecondsPerKilometer, pace.isFinite, pace > 0, pace < 36000 {
            let seconds = Int(pace.rounded())
            parts.append(String(format: "%d:%02d /km", seconds / 60, seconds % 60))
        }
        if let incline = step.treadmillInclinePercent ?? step.targetGradientPercent, incline.isFinite {
            parts.append(String(format: "%.1f %%", incline))
        }
        if let zone = step.targetHeartRateZone {
            parts.append("\(ATHLTHLocalization.isNorwegian ? "S" : "Z")\(zone)")
        } else if let source = step.sourceIntensityZoneLabel,
                  !source.isEmpty {
            parts.append(source)
        } else if exercise.familyID == "athlth:running:interval:4x4",
                  step.kind == .run, !step.isRestOrActiveRecovery {
            parts.append(ATHLTHLocalization.isNorwegian ? "S4–S5" : "Z4–Z5")
        }
        return parts.joined(separator: " · ")
    }
}
