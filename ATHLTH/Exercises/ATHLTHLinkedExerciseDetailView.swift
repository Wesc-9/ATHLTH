import SwiftUI

/// Reuses the library's full exercise card for workout and training-plan
/// timelines. A private exercise from another athlete remains a portable
/// preview until the recipient explicitly imports their own private copy.
struct ATHLTHLinkedExerciseDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore

    let block: WorkoutTemplateBlock
    var sharedByUsername: String? = nil
    var originalCreatorID: UUID? = nil
    var originalCreatorUsername: String? = nil
    var originalExerciseID: UUID? = nil
    var workoutEditor: AnyView? = nil
    var coachWeightSuggestion = false
    var preparationBlocks: [WorkoutTemplateBlock] = []
    var marketplaceRatingAction: (() -> Void)? = nil
    var marketplaceCanImport: (() async -> Bool)? = nil
    var onMarketplaceImport: (() -> Void)? = nil
    var marketplaceExtraActions: AnyView? = nil
    var marketplaceVersion: Int? = nil

    @State private var imported = false
    @State private var importing = false
    @State private var confirmReplacement = false

    private var matched: ExerciseLibraryEntry? {
        if originalCreatorID != nil || originalExerciseID != nil {
            // Received exercises are identified by immutable origin UUID,
            // never by a matching title. Several distinct personal exercises
            // are intentionally allowed to have the same visible name.
            guard let sourceID = originalExerciseID ?? block.exerciseID else {
                return nil
            }
            return library.customExercises.first {
                $0.exercise.sharedSourceExerciseID == sourceID
            }
        }
        // Reuse the library's revision-invalidated canonical resolver memo.
        return library.entryForWorkoutArtwork(block)
    }

    private var previewSnapshot: ExerciseSnapshot {
        let source = block.exerciseSnapshot ?? ExerciseSnapshot(
            name: block.title, instructions: [],
            primaryMuscles: [], secondaryMuscles: [],
            equipment: [], imageURL: nil
        )
        return ATHLTHExerciseReferenceResolver.safeImportedSnapshot(
            source, fallbackTitle: block.title
        ) ?? ExerciseSnapshot(
            name: block.title, instructions: [],
            primaryMuscles: [], secondaryMuscles: [],
            equipment: [], imageURL: nil
        )
    }

    private func displayEntry(matched: ExerciseLibraryEntry?) -> ExerciseLibraryEntry {
        if let matched, marketplaceVersion == nil { return matched }
        let details = previewSnapshot
        var exercise = Exercise(
            // A preview is not a new library item. Keep the same identity
            // across redraws so its image and detail state can be retained.
            id: block.exerciseID ?? block.editorDragID,
            origin: .publicCatalog,
            ownerID: nil,
            name: details.name,
            instructions: details.instructions,
            primaryMuscles: details.primaryMuscles,
            secondaryMuscles: details.secondaryMuscles ?? [],
            equipment: details.equipment,
            imageURL: nil,
            isVisibleOutsideOwnerLibrary: false
        )
        exercise.sharedByUsername = sharedByUsername
        exercise.originalCreatorID = originalCreatorID
        exercise.originalCreatorUsername = originalCreatorUsername
        exercise.originalExerciseID = originalExerciseID
        exercise.marketplaceVersion = marketplaceVersion
        return ExerciseLibraryEntry(
            id: exercise.id,
            exercise: exercise,
            source: .athlthCatalog,
            sourceIdentifier: nil,
            summary: nil, tips: [],
            category: "custom", difficulty: nil,
            bodyPart: details.primaryMuscles.first,
            imageStartURL: nil, imagePeakURL: nil
        )
    }

    private var plannedTargets: [(label: String, value: String)] {
        var result: [(label: String, value: String)] = []
        let warmupSets = preparationBlocks.reduce(0) { $0 + max(1, $1.setCount ?? 1) }
        if warmupSets > 0 {
            result.append((ATHLTHLocalization.choose(english: "Warm-up sets", norwegian: "Oppvarmingssett"), "\(warmupSets)"))
        }
        // Free strength training is one open session; "1 set" says nothing.
        if let sets = block.setCount, sets > 0,
           !ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block) {
            result.append((
                ATHLTHLocalization.choose(english: "Sets", norwegian: "Sett"),
                "\(sets)"
            ))
        }
        if let repetitions = block.repetitions, repetitions > 0 {
            let value = block.targetRepetitionsMaximum.map { maximum in
                maximum > repetitions
                    ? "\(repetitions)–\(maximum)" : "\(repetitions)"
            } ?? "\(repetitions)"
            result.append((
                ATHLTHLocalization.choose(english: "Reps", norwegian: "Reps"),
                value
            ))
        }
        if let rest = block.restBetweenSetsSeconds, rest > 0 {
            result.append((
                ATHLTHLocalization.choose(english: "Set rest", norwegian: "Settpause"),
                ATHLTHWorkoutStepCopy.duration(rest)
            ))
        }
        if let rpe = block.targetEffortRPE {
            result.append(("RPE", "\(rpe)/10"))
        }
        if let rir = block.targetRepsInReserve {
            result.append(("RIR", "\(rir)"))
        }
        if let weight = block.targetWeightKilograms, weight > 0 {
            result.append((
                coachWeightSuggestion
                    ? ATHLTHLocalization.choose(english: "Suggested weight", norwegian: "Vektforslag")
                    : ATHLTHLocalization.choose(english: "Target weight", norwegian: "Målvekt"),
                "\(weight.formatted()) kg"
            ))
        }
        return result
    }

    private var workoutTargetsStrip: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.rectangle")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(ATHLTHLocalization.choose(
                    english: "Targets in this workout",
                    norwegian: "Mål i denne treningsøkten"
                ))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            }
            if !preparationBlocks.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(english: "Preparation for this exercise", norwegian: "Oppvarming til denne øvelsen"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    ForEach(Array(preparationBlocks.enumerated()), id: \.offset) { _, warmup in
                        Text(warmup.targetText ?? warmup.title)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    Text(ATHLTHLocalization.choose(english: "Follow the workout order. These sets are not working sets.", norwegian: "Følg rekkefølgen i økten. Disse settene er ikke arbeidssett."))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(plannedTargets.enumerated()), id: \.offset) { _, target in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(target.label.uppercased())
                                .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            Text(target.value)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        .padding(.horizontal, 12)
                        .frame(minWidth: 85, minHeight: 56, alignment: .leading)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 13)
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(
            ATHLTHPlanDesign.warmSurface,
            in: RoundedRectangle(cornerRadius: 16)
        )
        .padding(.horizontal, 15)
    }

    private var canReplaceVersion: Bool {
        guard let marketplaceVersion, let matched else { return false }
        return matched.exercise.marketplaceVersion != marketplaceVersion && marketplaceCanImport != nil
    }

    private var importTitle: String {
        if canReplaceVersion, let marketplaceVersion {
            return ATHLTHLocalization.choose(english: "Use v\(marketplaceVersion) in My Exercises", norwegian: "Bruk v\(marketplaceVersion) i Mine øvelser")
        }
        return ATHLTHLocalization.choose(english: "Add to My Exercises", norwegian: "Legg til i Mine øvelser")
    }

    @ViewBuilder private var marketplaceActions: some View {
        if marketplaceCanImport != nil {
            Button(importTitle, systemImage: "square.and.arrow.down") { requestImport() }
                .disabled(importing || imported || (matched != nil && !canReplaceVersion))
        }
        if let marketplaceExtraActions { marketplaceExtraActions }
    }

    private func requestImport() {
        if canReplaceVersion { confirmReplacement = true }
        else { Task { await performImport(replace: false) } }
    }

    @MainActor private func performImport(replace: Bool) async {
        guard !importing, !imported else { return }
        importing = true
        defer { importing = false }
        let owner = session.profile.userID
        if let marketplaceCanImport, !(await marketplaceCanImport()) { return }
        guard owner == session.profile.userID else { return }
        let result = library.importSharedExercise(previewSnapshot, ownerID: owner,
            sourceExerciseID: originalExerciseID ?? block.exerciseID,
            sharedByUsername: sharedByUsername, originalCreatorID: originalCreatorID,
            originalCreatorUsername: originalCreatorUsername, originalExerciseID: originalExerciseID,
            marketplaceVersion: marketplaceVersion, replaceExistingVersion: replace)
        if result != nil { imported = true; onMarketplaceImport?() }
    }

    var body: some View {
        let matchedEntry = matched
        NavigationStack {
            VStack(spacing: 0) {
                if workoutEditor == nil && !plannedTargets.isEmpty {
                    workoutTargetsStrip
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                }
                if matchedEntry == nil {
                    HStack(spacing: 9) {
                        Image(systemName: "person.crop.square")
                        Text(block.exerciseSnapshot != nil
                             ? ATHLTHLocalization.choose(
                                english: "Exercise information shared by the plan creator",
                                norwegian: "Øvelsesinformasjon delt av den som laget planen")
                             : ATHLTHLocalization.choose(
                                english: "Not found in your exercise library. Details can be completed in My Exercises.",
                                norwegian: "Finnes ikke i øvelsesbiblioteket. Du kan fylle inn detaljer i Mine øvelser."))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(12)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 15)
                }

                ExerciseDetailView(
                    entry: displayEntry(matched: matchedEntry),
                    selectionTitle: nil,
                    onSelect: nil,
                    workoutEditor: workoutEditor,
                    onClose: { dismiss() },
                    marketplaceRatingAction: marketplaceRatingAction,
                    marketplaceExtraActions: marketplaceVersion == nil ? marketplaceExtraActions : AnyView(marketplaceActions)
                )
            }
            .confirmationDialog(ATHLTHLocalization.choose(english: "Replace exercise recipe?", norwegian: "Erstatte øvelsesinnholdet?"), isPresented: $confirmReplacement, titleVisibility: .visible) {
                Button(ATHLTHLocalization.choose(english: "Use selected version", norwegian: "Bruk valgt versjon")) { Task { await performImport(replace: true) } }
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            } message: { Text(ATHLTHLocalization.choose(english: "Your edited instructions will be replaced. Your recorded history and local exercise ID are kept.", norwegian: "Dine redigerte instruksjoner erstattes. Treningshistorikken og øvelsens lokale ID beholdes.")) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if matchedEntry == nil || canReplaceVersion {
                    VStack(spacing: 7) {
                        Button { requestImport() } label: {
                            Label(
                                imported
                                    ? ATHLTHLocalization.choose(
                                        english: "In My Exercises",
                                        norwegian: "I Mine øvelser")
                                    : importTitle,
                                systemImage: imported
                                    ? "checkmark.circle.fill"
                                    : "square.and.arrow.down"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(imported || importing || (marketplaceVersion != nil && marketplaceCanImport == nil))

                        if block.exerciseSnapshot == nil {
                            Text(ATHLTHLocalization.choose(
                                english: "Only the exercise name was supplied. Review the technique before training.",
                                norwegian: "Kun øvelsesnavnet fulgte med. Kontroller teknikken før du trener."
                            ))
                            .font(.caption2)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial)
                }
            }
 
        }
    }
}
