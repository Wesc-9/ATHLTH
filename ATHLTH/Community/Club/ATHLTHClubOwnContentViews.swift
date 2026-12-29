import SwiftUI
import Supabase

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// Those who can add content choose what the club gets from their own library.
struct ATHLTHClubOwnContentPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let group: CommunityGroupRecord
    /// What this athlete already has in the club, as kind and id.
    let shared: Set<String>
    let onChange: @MainActor () async -> Void

    @State private var kind: LibraryFavoriteKind = .workout
    @State private var query = ""
    @State private var selected: Set<String> = []
    @State private var added: Set<String> = []
    @State private var saving = false
    @State private var problem: String?

    private func items(_ kind: LibraryFavoriteKind) -> [ATHLTHClubOwnItem] {
        let owner = session.profile.userID
        switch kind {
        case .plan: return ATHLTHClubOwnContent.plans(session.planTemplates + session.trainingPlans, owner: owner)
        case .workout:
            return ATHLTHClubOwnContent.workouts(saved: session.personalWorkoutTemplates, running: runningLibrary.customTemplates)
        case .exercise: return ATHLTHClubOwnContent.exercises(exerciseLibrary.customExercises, owner: owner)
        case .route: return ATHLTHClubOwnContent.routes(session.libraryRoutes, owner: owner)
        }
    }

    var body: some View {
        let all = items(kind)
        let shown = all.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("The club gets a copy. Your own stays as it is.",
                            "Klubben får en kopi. Din egen endres ikke."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Picker(tr("Type", "Type"), selection: $kind) {
                        ForEach(LibraryFavoriteKind.allCases) { value in Text(value.title).tag(value) }
                    }
                    .pickerStyle(.segmented)
                    if all.isEmpty {
                        ContentUnavailableView(
                            tr("Nothing of your own here yet", "Ingenting eget her ennå"),
                            systemImage: kind.systemImage,
                            description: Text(tr("What you got from others cannot be shared further.",
                                                 "Det du har fått fra andre, kan ikke deles videre.")))
                    } else {
                        ATHLTHLibrarySearchField(text: $query, englishPlaceholder: "Search my library",
                                                 norwegianPlaceholder: "Søk i mitt bibliotek")
                        LazyVStack(spacing: 10) {
                            ForEach(shown) { item in row(item) }
                        }
                        if shown.isEmpty {
                            Text(tr("No matches.", "Ingen treff."))
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("From my library", "Fra mitt bibliotek"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }.disabled(saving)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .interactiveDismissDisabled(saving)
        }
        .tint(group.clubTheme.emerald)
    }

    private func row(_ item: ATHLTHClubOwnItem) -> some View {
        let isSelected = selected.contains(item.id)
        let inClub = shared.contains(item.id) || added.contains(item.id)
        return Button {
            if isSelected { selected.remove(item.id) } else { selected.insert(item.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 36, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                    Text(inClub ? tr("In the club · choose to update", "Ligger i klubben · velg for å oppdatere") : item.detail)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? group.clubTheme.emerald : ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .athlthPlanCard(radius: 15)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button { Task { await share() } } label: {
                ATHLTHClubBottomLabel(
                    title: selected.count > 1
                        ? tr("Add \(selected.count) to the club", "Legg \(selected.count) i klubben")
                        : tr("Add to the club", "Legg i klubben"),
                    symbol: "plus", theme: group.clubTheme, busy: saving)
            }
            .buttonStyle(.plain)
            .disabled(selected.isEmpty || saving)
            .opacity(selected.isEmpty ? 0.5 : 1)
        }
        .athlthClubBottomBar()
    }

    @MainActor private func share() async {
        guard !saving, session.signedIn else { return }
        let account = session.profile.userID
        // The selection is kept when the athlete looks through the other kinds.
        let picked = LibraryFavoriteKind.allCases.flatMap { items($0) }.filter { selected.contains($0.id) }
        saving = true
        problem = nil
        for item in picked {
            do {
                let payload = try ATHLTHClubOwnContent.payload(
                    item, library: exerciseLibrary.allExercises, owner: account,
                    username: session.profile.username, hidesRouteEnds: settings.hideRouteStartAndEnd)
                try await ATHLTHClubOwnContent.share(item, payload: payload, club: group.id)
                guard session.profile.userID == account else { saving = false; return }
                added.insert(item.id)
                selected.remove(item.id)
            } catch let error as ATHLTHClubOwnContent.Problem {
                problem = item.title + ": " + (error.errorDescription ?? "")
            } catch {
                problem = tr("Some of it was not added. Check your connection and try again.",
                             "Noe ble ikke lagt til. Sjekk nettet og prøv igjen.")
            }
        }
        await onChange()
        saving = false
        if problem == nil { dismiss() }
    }
}

/// Makes something new with the same builders as the library, for the club, for
/// the athlete's own library, or for both.
struct ATHLTHClubCreateContentView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let group: CommunityGroupRecord
    let onChange: @MainActor () async -> Void

    @State private var toClub = true
    @State private var toMine = true
    @State private var building: LibraryFavoriteKind?
    @State private var made: ATHLTHClubOwnItem?
    @State private var saving = false
    @State private var problem: String?
    @State private var done: String?
    @State private var askingToLeave = false
    // A plan is found again by what was there before the builder opened.
    @State private var plansBefore: Set<UUID> = []
    @State private var inactiveBefore: Set<UUID> = []
    @State private var openedAt = Date()
    @State private var planDraftID = UUID()

    private var theme: CommunityClubTheme { group.clubTheme }
    /// Made, but not stored anywhere yet.
    private var isUnsaved: Bool {
        guard let made, !toMine else { return false }
        return made.kind == .workout || made.kind == .route
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    destinations
                    if let made, problem != nil { retry(made) } else { kinds }
                    if let done {
                        Label(done, systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.emerald)
                    }
                    if saving { ProgressView().frame(maxWidth: .infinity) }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Create new", "Lag nytt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) {
                        if made != nil && isUnsaved { askingToLeave = true } else { dismiss() }
                    }
                    .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving || (made != nil && isUnsaved))
            .confirmationDialog(tr("It is not saved yet", "Det er ikke lagret ennå"),
                                isPresented: $askingToLeave, titleVisibility: .visible) {
                Button(tr("Save to my library", "Lagre i mitt bibliotek")) { keepMine(); dismiss() }
                Button(tr("Discard", "Forkast"), role: .destructive) { dismiss() }
            }
            .sheet(item: $building, onDismiss: { Task { await finish() } }) { builder($0) }
        }
        .tint(theme.emerald)
    }

    private var destinations: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Where should it be saved?", "Hvor skal det lagres?"))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Toggle(isOn: $toClub) { Label(group.name, systemImage: "person.3") }
            Divider()
            Toggle(isOn: $toMine) { Label(tr("My library", "Mitt bibliotek"), systemImage: "books.vertical") }
            if !toClub && !toMine {
                Text(tr("Choose at least one place.", "Velg minst ett sted."))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(16)
        .athlthPlanCard()
        .disabled(saving || made != nil)
    }

    private var kinds: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("What do you want to make?", "Hva vil du lage?"))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(LibraryFavoriteKind.allCases) { kind in
                    Button { open(kind) } label: {
                        VStack(spacing: 10) {
                            Image(systemName: kind.systemImage).font(.title2).foregroundStyle(theme.emerald)
                            Text(createTitle(kind)).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 104)
                        .athlthPlanCard()
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .disabled(saving || (!toClub && !toMine))
            .opacity(!toClub && !toMine ? 0.5 : 1)
        }
    }

    private func createTitle(_ kind: LibraryFavoriteKind) -> String {
        switch kind {
        case .plan: tr("Training plan", "Treningsplan")
        case .workout: tr("Workout", "Økt")
        case .exercise: tr("Exercise", "Øvelse")
        case .route: tr("Route", "Rute")
        }
    }

    private func retry(_ item: ATHLTHClubOwnItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.title).font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
            Label(problem ?? "", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
            Button { Task { await deliver(item) } } label: {
                ATHLTHClubBottomLabel(title: tr("Try again", "Prøv igjen"), symbol: "arrow.clockwise", theme: theme, busy: saving)
            }
            .buttonStyle(.plain)
            Button(isUnsaved ? tr("Save to my library instead", "Lagre i mitt bibliotek i stedet")
                   : tr("Keep it in my library only", "Behold bare i mitt bibliotek")) {
                keepMine()
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(16)
        .athlthPlanCard()
        .disabled(saving)
    }

    // MARK: Builders

    private func open(_ kind: LibraryFavoriteKind) {
        made = nil
        problem = nil
        done = nil
        openedAt = Date()
        planDraftID = UUID()
        plansBefore = Set((session.planTemplates + session.trainingPlans).map(\.id))
        inactiveBefore = session.deactivatedTrainingPlanIDs
        building = kind
    }

    @ViewBuilder
    private func builder(_ kind: LibraryFavoriteKind) -> some View {
        switch kind {
        case .plan:
            ATHLTHTrainProgramComposerView(draftID: planDraftID)
        case .workout:
            WorkoutTemplateBuilderView(draftContext: "club-library-workout", onSaveToLibrary: { workout in
                guard toMine else {
                    made = ATHLTHClubOwnItem(sourceID: workout.id, source: .workout(workout))
                    return
                }
                let id = session.saveSharedWorkout(workout)
                let saved = session.savedWorkoutTemplates.first { $0.id == id } ?? workout
                made = ATHLTHClubOwnItem(sourceID: id, source: .workout(saved))
            })
        case .exercise:
            CustomExerciseEditorView(onSaved: { made = ATHLTHClubOwnItem(sourceID: $0.id, source: .exercise($0)) })
        case .route:
            NavigationStack {
                RunRouteBuilderView(
                    onSavedRoute: { made = ATHLTHClubOwnItem(sourceID: $0.id, source: .route($0)) },
                    // Without a place in Mine, the route is handed over unsaved.
                    selectsRouteForWorkout: !toMine, savingRouteIsOptional: !toMine)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Close", "Lukk")) { building = nil }
                        }
                    }
            }
        }
    }

    @MainActor private func finish() async {
        if made == nil {
            let owner = session.profile.userID
            made = (session.trainingPlans + session.planTemplates)
                .filter { !plansBefore.contains($0.id) && $0.ownerID == owner && $0.createdAt >= openedAt }
                .max { $0.createdAt < $1.createdAt }
                .map { ATHLTHClubOwnItem(sourceID: $0.id, source: .plan($0)) }
        }
        // Closed without saving.
        guard let made else { return }
        await deliver(made)
    }

    @MainActor private func deliver(_ item: ATHLTHClubOwnItem) async {
        guard !saving, session.signedIn else { return }
        guard toClub else {
            made = nil
            done = tr("Saved in your library", "Lagret i ditt bibliotek")
            return
        }
        let account = session.profile.userID
        saving = true
        problem = nil
        defer { saving = false }
        do {
            let payload = try ATHLTHClubOwnContent.payload(
                item, library: exerciseLibrary.allExercises, owner: account,
                username: session.profile.username, hidesRouteEnds: settings.hideRouteStartAndEnd)
            try await ATHLTHClubOwnContent.share(item, payload: payload, club: group.id)
            guard session.profile.userID == account else { return }
            if !toMine { removeMine(item) }
            made = nil
            done = toMine
                ? tr("Saved in the club and in your library", "Lagret i klubben og i ditt bibliotek")
                : tr("Saved in the club", "Lagret i klubben")
            await onChange()
        } catch let error as ATHLTHClubOwnContent.Problem {
            problem = error.errorDescription
        } catch {
            problem = tr("It was not added to the club. Check your connection and try again.",
                         "Det ble ikke lagt i klubben. Sjekk nettet og prøv igjen.")
        }
    }

    /// The plan and exercise builders always save. When only the club was
    /// chosen, the personal copy goes once the club has its own.
    private func removeMine(_ item: ATHLTHClubOwnItem) {
        switch item.source {
        case .plan(let plan):
            if session.planTemplates.contains(where: { $0.id == plan.id }) { session.deletePlanTemplate(plan.id) }
            if session.trainingPlan(withID: plan.id) != nil { session.deleteTrainingPlan(plan.id) }
            // A plan that had to give way for it is active again.
            for id in session.deactivatedTrainingPlanIDs.subtracting(inactiveBefore) {
                _ = session.resumeTrainingPlan(id)
            }
        case .exercise(let entry):
            // Shared with friends or everyone in the builder: that choice stands.
            if entry.exercise.resolvedVisibility == .privateOnly { exerciseLibrary.deleteCustomExercise(entry.id) }
        case .workout, .route:
            break
        }
    }

    private func keepMine() {
        if isUnsaved, let made {
            switch made.source {
            case .workout(let workout): session.saveSharedWorkout(workout)
            case .route(let route):
                var mine = route
                mine.visibility = .privateOnly
                session.addImportedRoute(mine)
            case .plan, .exercise: break
            }
        }
        made = nil
        problem = nil
        done = tr("Saved in your library", "Lagret i ditt bibliotek")
    }
}

/// Something a member shared with the club. Saving it makes a private copy.
struct ATHLTHClubSharedContentDetail: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore

    let itemID: UUID
    let sourceID: UUID
    let kind: LibraryFavoriteKind
    let title: String
    let owner: UUID
    let ownerName: String?

    private enum Content {
        case plan(TrainingPlan), workout(PlannedSession), exercise(ATHLTHSharedExerciseAttachment), route(TrainingRoute)
    }
    private struct Row: Decodable { let payload: String? }

    @State private var content: Content?
    @State private var failed = false

    var body: some View {
        Group {
            if social.isMarketplaceCreatorBlocked(owner) || failed {
                ContentUnavailableView(tr("Content unavailable", "Innholdet er ikke tilgjengelig"), systemImage: "books.vertical")
            } else if let content {
                page(content)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: itemID) { await load() }
    }

    @ViewBuilder
    private func page(_ content: Content) -> some View {
        switch content {
        case .plan(let plan):
            ATHLTHReusablePlanLibraryPreview(plan: plan, onSchedule: nil)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    saveButton(saved: session.planTemplates.contains {
                        $0.sharedSourceOwnerID == owner && $0.sharedSourcePlanID == sourceID
                    }) { session.saveSharedPlan(plan, sourceOwnerID: owner, sourcePlanID: sourceID) }
                }
        case .workout(let workout):
            scroll {
                ATHLTHWorkoutRecipePreview(
                    title: workout.title, summary: workout.notes ?? "",
                    category: workout.workoutCategory ?? "custom", symbol: workout.kind.systemImage,
                    difficulty: nil, durationMinutes: workout.durationMinutes,
                    blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout))
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveButton(saved: session.savedWorkoutTemplates.contains {
                    $0.sharedSourceOwnerID == owner && $0.sharedSourceSessionID == sourceID
                }) { session.saveSharedWorkout(workout, sourceOwnerID: owner, sourceSessionID: sourceID) }
            }
        case .exercise(let exercise):
            // The page has its own button for a private copy.
            ATHLTHLinkedExerciseDetailView(
                block: exercise.previewBlock, sharedByUsername: exercise.originalCreatorUsername,
                originalCreatorID: owner, originalCreatorUsername: exercise.originalCreatorUsername,
                originalExerciseID: sourceID)
        case .route(let route):
            scroll {
                RouteMapSnapshotThumbnail(route: route, height: 280)
                    .clipShape(.rect(cornerRadius: 22))
                Text(route.distanceKilometers.formatted(.number.precision(.fractionLength(1))) + " km")
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if let climb = route.elevationGainMeters, climb > 0 {
                    Label(tr("\(Int(climb.rounded())) m climb", "\(Int(climb.rounded())) høydemeter"), systemImage: "mountain.2")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveButton(saved: session.libraryRoutes.contains { $0.sharedSourceRouteID == sourceID }) {
                    session.saveSharedRoute(route, sourceOwnerID: owner, sourceRouteID: sourceID)
                }
            }
        }
    }

    private func scroll<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let ownerName {
                    Text(tr("Shared by \(ownerName)", "Delt av \(ownerName)"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                inner()
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func saveButton(saved: Bool, action: @escaping () -> Void) -> some View {
        if owner != session.profile.userID {
            Button { if !saved { action() } } label: {
                Label(saved ? tr("In my library", "Ligger i mitt bibliotek") : tr("Add to my library", "Legg i mitt bibliotek"),
                      systemImage: saved ? "checkmark" : "square.and.arrow.down")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accentDeep)
            .disabled(saved)
            .padding(14)
            .background(ATHLTHPlanDesign.canvas)
        }
    }

    @MainActor private func load() async {
        guard content == nil else { return }
        do {
            let row: Row = try await SupabaseEnvironment.client
                .from("community_group_library_items").select("payload")
                .eq("id", value: itemID).single().execute().value
            let data = Data((row.payload ?? "").utf8), decoder = JSONDecoder()
            switch kind {
            case .plan: content = .plan(try decoder.decode(TrainingPlan.self, from: data))
            case .workout: content = .workout(try decoder.decode(PlannedSession.self, from: data))
            case .exercise: content = .exercise(try decoder.decode(ATHLTHSharedExerciseAttachment.self, from: data))
            case .route: content = .route(try decoder.decode(TrainingRoute.self, from: data))
            }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
