import SwiftUI

/// A fresh library surface for the rebuilt Train tab.
/// It reads existing saved data but does not reuse the legacy library layout.
struct ATHLTHTrainLibraryPremiumView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let onOpenPlan: () -> Void
    var onOpenSelectedPlan: ((UUID) -> Void)? = nil
    var startWithWorkouts: Bool = false
    var onPlanCreated: ((UUID) -> Void)? = nil

    @StateObject private var catalog = TrainingPlanLibraryStore()
    @State private var section: LibrarySection = .plans
    @State private var query = ""
    @State private var queryInput = ""
    @State private var exerciseGroup = ""
    @State private var exerciseStartIndex = 0
    @State private var exerciseVisibleLimit = ATHLTHLibraryPagination.pageSize
    @State private var exercisePageRevision = 0
    @State private var displayMode: ATHLTHLibraryDisplayMode = .list
    @State private var libraryViewWidth: CGFloat = 390
    @State private var selectedTemplate: TrainingPlan?
    @State private var selectedCatalogPlan: TrainingPlanCatalogEntry?
    @State private var selectedWorkout: PlannedSession?
    @State private var selectedExercise: ExerciseLibraryEntry?
    @State private var showingCreatePlan = false
    @State private var alertMessage: String?

    private let ink = Color(red: 0.18, green: 0.18, blue: 0.17)
    private let secondary = Color(red: 0.46, green: 0.45, blue: 0.43)
    private let champagne = Color(red: 0.65, green: 0.53, blue: 0.35)
    private let paper = Color(red: 0.98, green: 0.97, blue: 0.95)
    private let line = Color(red: 0.89, green: 0.87, blue: 0.84)

    private enum LibrarySection: String, CaseIterable, Identifiable {
        case plans
        case workouts
        case exercises
        var id: String { rawValue }
        var label: String {
            switch self {
            case .plans: return ATHLTHLocalization.choose(english: "Plans", norwegian: "Planer")
            case .workouts: return ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter")
            case .exercises: return ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
            }
        }
    }

    private var sectionIndex: Binding<Int> {
        Binding(
            get: { LibrarySection.allCases.firstIndex(of: section) ?? 0 },
            set: { index in
                guard LibrarySection.allCases.indices.contains(index) else { return }
                section = LibrarySection.allCases[index]
                query = ""
                queryInput = ""
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    eyebrow(tr("TRAINING RESOURCES", "DIN TRENINGSSAMLING"))
                    Text(tr("Library", "Bibliotek"))
                        .font(.system(size: 35, weight: .regular, design: .serif))
                        .foregroundStyle(ink)
                }
                Spacer()
                ATHLTHLibraryDisplayPicker(selection: $displayMode)
            }

            Text(tr(
                "Everything in one place. Reuse a complete plan, pick a workout, or find your next exercise.",
                "Planer, lagrede økter og øvelser samlet på ett sted – klare for neste treningsprogram."
            ))
            .font(.subheadline)
            .foregroundStyle(secondary)
            .fixedSize(horizontal: false, vertical: true)

            ATHLTHLibraryGlossyTabRow(
                titles: LibrarySection.allCases.map(\.label),
                selection: sectionIndex,
                identifiers: LibrarySection.allCases.map {
                    "train-library-category-\($0.rawValue)"
                }
            )

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(secondary)
                TextField(searchPrompt, text: $queryInput)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !queryInput.isEmpty {
                    Button {
                        query = ""
                        queryInput = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 46)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(line, lineWidth: 0.7)
            }

            switch section {
            case .plans: planLibrary
            case .workouts: workoutLibrary
            case .exercises: exerciseLibraryContent
            }
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            libraryViewWidth = width
        }
        .onAppear {
            displayMode = .load(userID: session.profile.userID)
            if startWithWorkouts {
                section = .workouts
            }
        }
        .onChange(of: session.profile.userID) { _, id in
            displayMode = .load(userID: id)
        }
        .onChange(of: displayMode) { _, value in
            value.save(userID: session.profile.userID)
        }
        .onChange(of: query) { _, _ in
            // Filter existing rows without remounting their scroll view.
            // An explicit alphabet-index selection is the only reason to
            // reset its identity.
            exerciseStartIndex = 0
            exerciseVisibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onChange(of: exerciseGroup) { _, _ in
            exerciseStartIndex = 0
            exerciseVisibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .task(id: section) {
            // The library is split into separate resources. Opening plans
            // must not automatically initiate the exercise catalog request.
            switch section {
            case .plans: await catalog.refresh()
            case .exercises: await exerciseLibrary.refresh()
            case .workouts: break
            }
        }
        .task(id: queryInput) {
            do {
                try await Task.sleep(for: .milliseconds(180))
            } catch { return }
            guard !Task.isCancelled else { return }
            query = queryInput
        }
        .sheet(isPresented: $showingCreatePlan) {
            ATHLTHTrainProgramComposerView { planID in
                onPlanCreated?(planID)
                onOpenPlan()
            }
        }
        .sheet(item: $selectedTemplate) { plan in
            templatePreview(plan)
        }
        .sheet(item: $selectedCatalogPlan) { entry in
            catalogPreview(entry)
        }
        .sheet(item: $selectedWorkout) { workout in
            workoutPreview(workout)
        }
        .sheet(item: $selectedExercise) { exercise in
            exercisePreview(exercise)
        }
        .alert(tr("Plan library", "Treningsbibliotek"),
               isPresented: Binding(
                get: { alertMessage != nil },
                set: { shown in if !shown { alertMessage = nil } }
               )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var searchPrompt: String {
        switch section {
        case .plans: return tr("Find a plan", "Søk etter treningsplan")
        case .workouts: return tr("Find a workout", "Søk etter økt")
        case .exercises: return tr("Exercise or muscle group", "Øvelse eller muskelgruppe")
        }
    }

    /// The whole Library uses a consistent Norwegian A–Å title order.
    private func alphabetized<T>(
        _ items: [T], by title: KeyPath<T, String>
    ) -> [T] {
        items.sorted {
            $0[keyPath: title].compare(
                $1[keyPath: title],
                options: [.caseInsensitive, .numeric],
                locale: ATHLTHExerciseAlphabet.locale
            ) == .orderedAscending
        }
    }

    private var libraryColumns: [GridItem] {
        ATHLTHLibraryGridColumns.make(
            mode: displayMode,
            width: libraryViewWidth,
            reservedHorizontalSpace: 35,
            accessibilityText: dynamicTypeSize.isAccessibilitySize
        )
    }

    @ViewBuilder
    private func libraryCard(title: String, detail: String, icon: String) -> some View {
        if displayMode == .grid {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .light))
                    .foregroundStyle(champagne)
                    .frame(width: 40, height: 40)
                    .background(paper, in: RoundedRectangle(cornerRadius: 11))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(secondary)
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
            .padding(13)
            .librarySurface(line: line)
        } else {
            planRow(title: title, detail: detail, icon: icon)
        }
    }

    private var planLibrary: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { showingCreatePlan = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 37, height: 37)
                        .background(.white.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Create your own plan", "Bygg din egen treningsplan"))
                            .font(.subheadline.weight(.semibold))
                        Text(tr("Every week and workout is yours to control",
                                "Full kontroll på uker, økter og progresjon"))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.74))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.white)
                .padding(15)
                .background(ink, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)

            if !session.trainingPlans.isEmpty {
                sectionTitle(tr("MY PROGRAMS", "MINE TRENINGSPROGRAM"))
                LazyVGrid(columns: libraryColumns, spacing: 10) {
                ForEach(alphabetized(
                    session.trainingPlans.filter { matches($0.title, $0.summary) },
                    by: \.title
                )) { plan in
                    Button {
                        if let onOpenSelectedPlan {
                            onOpenSelectedPlan(plan.id)
                        } else {
                            onOpenPlan()
                        }
                    } label: {
                        libraryCard(
                            title: plan.title,
                            detail: tr("\(plan.weeks.count) weeks · Scheduled",
                                       "\(plan.weeks.count) uker · Planlagt"),
                            icon: "calendar.badge.clock"
                        )
                    }
                    .buttonStyle(.plain)
                }
                }
            }

            if !session.planTemplates.isEmpty {
                sectionTitle(tr("SAVED PLANS", "LAGREDE PLANER"))
                LazyVGrid(columns: libraryColumns, spacing: 10) {
                ForEach(alphabetized(
                    session.planTemplates.filter { matches($0.title, $0.summary) },
                    by: \.title
                )) { plan in
                    Button { selectedTemplate = plan } label: {
                        libraryCard(
                            title: plan.title,
                            detail: tr("\(plan.weeks.count) weeks · Reusable",
                                       "\(plan.weeks.count) uker · Klar for gjenbruk"),
                            icon: "bookmark"
                        )
                    }
                    .buttonStyle(.plain)
                }
                }
            }

            if !catalog.entries.isEmpty {
                sectionTitle(tr("TRAINING TEMPLATES", "FERDIGE TRENINGSMALER"))
                LazyVGrid(columns: libraryColumns, spacing: 10) {
                ForEach(alphabetized(
                    catalog.entries.filter {
                        matches($0.title, $0.summary, $0.categoryTitle)
                    }, by: \.title
                ).prefix(30)) { entry in
                    Button { selectedCatalogPlan = entry } label: {
                        libraryCard(
                            title: entry.title,
                            detail: "\(entry.durationWeeks) " + tr("weeks", "uker")
                                + " · \(entry.sessionsPerWeek) " + tr("sessions/week", "økter/uke"),
                            icon: "square.stack.3d.up"
                        )
                    }
                    .buttonStyle(.plain)
                }
                }
            }
        }
    }

    private var workoutLibrary: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionTitle(tr("SAVED WORKOUTS", "LAGREDE ØKTER"))
            if session.savedWorkoutTemplates.isEmpty && runningLibrary.allTemplates.isEmpty {
                emptySection(
                    tr("No saved workouts yet", "Ingen lagrede økter ennå"),
                    tr("Workouts you save can be reused in your training plan.",
                       "Økter du lagrer skal kunne brukes igjen i treningsplanen.")
                )
            }
            LazyVGrid(columns: libraryColumns, spacing: 10) {
            ForEach(alphabetized(
                session.savedWorkoutTemplates.filter { matches($0.title) },
                by: \.title
            )) { workout in
                Button { selectedWorkout = workout } label: {
                    libraryCard(
                        title: workout.title,
                        detail: workout.kind.title + workout.durationMinutes.map {
                            " · \($0) min"
                        }.orEmpty,
                        icon: workout.kind.systemImage
                    )
                }
                .buttonStyle(.plain)
            }
            }
            if !runningLibrary.allTemplates.isEmpty {
                sectionTitle(tr("RUNNING WORKOUTS", "LØPEØKTER"))
                LazyVGrid(columns: libraryColumns, spacing: 10) {
                ForEach(alphabetized(
                    runningLibrary.allTemplates.filter { matches($0.title) },
                    by: \.title
                ).prefix(30)) { workout in
                    HStack(spacing: 13) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(champagne)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(workout.title)
                                .font(.subheadline.weight(.medium))
                            Text(tr("Running workout template", "Lagret løpeprogram"))
                                .font(.caption)
                                .foregroundStyle(secondary)
                        }
                        Spacer()
                        Image(systemName: "bookmark")
                            .foregroundStyle(secondary)
                    }
                    .padding(14)
                    .librarySurface(line: line)
                }
                }
            }
            Button(action: onOpenPlan) {
                Label(tr("Add a workout in your plan", "Legg til økt i treningsplan"),
                      systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(paper, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    /// Train and the full Exercise Library now use the same cached search and
    /// localized A–Å order. The prior full-array filter + 65-row pagination
    /// made distant letters inaccessible without repeated "show more" taps.
    private var exerciseLibraryContent: some View {
        let entries = exerciseLibrary.search(
            query: query,
            bodyPart: exerciseGroup.isEmpty ? nil : exerciseGroup
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle(tr("EXERCISE INDEX", "ØVELSESBIBLIOTEK"))
                Spacer()
                Text("\(entries.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(tr("All", "Alle"), group: "")
                    ForEach(ExerciseMuscleGroup.allCases) { muscle in
                        filterChip(muscle.title, group: muscle.rawValue)
                    }
                }
            }

            if entries.isEmpty {
                emptySection(
                    tr("No matching exercises", "Fant ingen øvelser"),
                    tr("Try a different name or muscle group.",
                       "Prøv et annet navn eller en muskelgruppe.")
                )
            } else {
                ScrollViewReader { _ in
                    ScrollView {
                        LazyVGrid(columns: libraryColumns, spacing: 9) {
                            ForEach(
                                ATHLTHLibraryAlphabetWindow.visible(
                                    entries, start: exerciseStartIndex,
                                    limit: exerciseVisibleLimit
                                )
                            ) { entry in
                                Button { selectedExercise = entry } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 10) {
                                            Image(systemName: "dumbbell")
                                                .font(.system(size: 17, weight: .light))
                                                .foregroundStyle(champagne)
                                                .frame(width: 43, height: 43)
                                                .background(
                                                    paper, in: RoundedRectangle(cornerRadius: 11)
                                                )
                                            if displayMode == .list {
                                                Text(exerciseLibrary.localizedExerciseName(entry))
                                                    .font(.subheadline.weight(.medium))
                                                    .lineLimit(2)
                                                Spacer(minLength: 0)
                                                Image(systemName: "chevron.right")
                                                    .font(.caption2)
                                                    .foregroundStyle(secondary)
                                            }
                                        }
                                        if displayMode == .grid {
                                            Text(exerciseLibrary.localizedExerciseName(entry))
                                                .font(.subheadline.weight(.medium))
                                                .lineLimit(2)
                                        }
                                        Text(entry.bodyPart.map {
                                            exerciseLibrary.localizedBodyPartTitle($0)
                                        } ?? entry.category ?? tr("Exercise", "Øvelse"))
                                            .font(.caption)
                                            .foregroundStyle(secondary)
                                            .lineLimit(2)
                                        if displayMode == .grid { Spacer(minLength: 0) }
                                    }
                                    .frame(
                                        maxWidth: .infinity,
                                        minHeight: displayMode == .grid ? 132 : 57,
                                        alignment: .topLeading
                                    )
                                    .padding(10)
                                    .librarySurface(line: line)
                                }
                                .buttonStyle(.plain)
                                .id(entry.id)
                            }
                        }
                        .padding(.leading, 2)
                        .padding(.trailing, 33)
                        .padding(.vertical, 6)
                        ATHLTHLibraryLoadMoreButton(
                            shown: min(
                                exerciseVisibleLimit,
                                ATHLTHLibraryAlphabetWindow.remaining(
                                    total: entries.count, start: exerciseStartIndex
                                )
                            ),
                            total: ATHLTHLibraryAlphabetWindow.remaining(
                                total: entries.count, start: exerciseStartIndex
                            )
                        ) {
                            exerciseVisibleLimit += ATHLTHLibraryPagination.pageSize
                        }
                        .padding(.trailing, 33)
                    }
                    .id(exercisePageRevision)
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .frame(height: 470)
                    .overlay(alignment: .trailing) {
                        ATHLTHExerciseAlphabetIndex(
                            targets: exerciseLibrary.alphabetIndexTargets(for: entries),
                            onJump: { id in
                                guard let index = ATHLTHExerciseAlphabetPage.startIndex(
                                    for: id, in: entries
                                ) else { return }
                                exerciseStartIndex = index
                                exerciseVisibleLimit = ATHLTHLibraryPagination.pageSize
                                exercisePageRevision += 1
                            }
                        )
                        .padding(.trailing, 3)
                    }
                }
            }

            if !exerciseLibrary.repDBExercises.isEmpty {
                Link(destination: URL(string: "https://repdb.co")!) {
                    Text(ATHLTHLocalization.choose(english: "Exercise data by RepDB (repdb.co)", norwegian: "Øvelsesdata fra RepDB (repdb.co)"))
                        .font(.caption2)
                        .foregroundStyle(secondary)
                }
                .padding(.top, 4)
            }
        }
    }

    private func templatePreview(_ plan: TrainingPlan) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    previewHeading(plan.title, subtitle: tr(
                        "Saved plan · \(plan.weeks.count) weeks",
                        "Lagret plan · \(plan.weeks.count) uker"
                    ))
                    Text(plan.summary)
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                    ForEach(plan.weeks.prefix(2)) { week in
                        Text(tr("Week \(week.weekNumber)", "Uke \(week.weekNumber)"))
                            .font(.headline)
                        ForEach(week.days) { day in
                            ForEach(day.sessions) { workout in
                                planRow(
                                    title: workout.title,
                                    detail: workout.kind.title,
                                    icon: workout.kind.systemImage
                                )
                            }
                        }
                    }
                    Button {
                        let created = session.usePlanTemplate(
                            plan.id,
                            startDate: session.suggestedTrainingPlanStartDate
                        )
                        if let created {
                            selectedTemplate = nil
                            onPlanCreated?(created.id)
                            if let onOpenSelectedPlan {
                                onOpenSelectedPlan(created.id)
                            } else {
                                onOpenPlan()
                            }
                        } else {
                            alertMessage = tr(
                                "The selected dates conflict with another plan. Change your schedule before starting.",
                                "Datoene kolliderer med en annen plan. Endre planperioden før du starter."
                            )
                        }
                    } label: {
                        primaryLabel(tr("Use a copy of this plan", "Bruk en kopi av denne planen"))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle(tr("Saved plan", "Lagret plan"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func catalogPreview(_ entry: TrainingPlanCatalogEntry) -> some View {
        NavigationStack {
            // Use the same full, editable catalog detail flow in the new
            // Train Library. Avoid the old miniature save-only preview.
            TrainingPlanCatalogDetailView(entry: entry)
        }
    }

    private func workoutPreview(_ workout: PlannedSession) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    previewHeading(workout.title, subtitle: workout.kind.title)
                    if let minutes = workout.durationMinutes {
                        Label("\(minutes) min", systemImage: "clock")
                            .font(.subheadline)
                    }
                    ForEach(workout.exercises) { exercise in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(exercise.embeddedExercise.displayName)
                                .font(.subheadline.weight(.semibold))
                            Text(exercise.compactTargetSummary)
                                .font(.caption)
                                .foregroundStyle(secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .librarySurface(line: line)
                    }
                    Button {
                        selectedWorkout = nil
                        onOpenPlan()
                    } label: {
                        primaryLabel(tr("Open my training plan", "Åpne treningsplanen"))
                    }
                    .buttonStyle(.plain)
                    Text(tr("Choose a day in the plan editor to reuse this workout.",
                            "Velg en dag i planeditoren for å bruke økten igjen."))
                        .font(.caption)
                        .foregroundStyle(secondary)
                }
                .padding(20)
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle(tr("Saved workout", "Lagret økt"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func exercisePreview(_ entry: ExerciseLibraryEntry) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    previewHeading(entry.name, subtitle: entry.bodyPart ?? "")
                    if let summary = entry.summary, !summary.isEmpty {
                        Text(summary).font(.subheadline).foregroundStyle(secondary)
                    }
                    if !entry.tips.isEmpty {
                        sectionTitle(tr("TECHNIQUE", "TEKNIKK"))
                        ForEach(entry.tips.prefix(8), id: \.self) { tip in
                            Label(tip, systemImage: "checkmark")
                                .font(.subheadline)
                        }
                    }
                    Button {
                        selectedExercise = nil
                        onOpenPlan()
                    } label: {
                        primaryLabel(tr("Add through plan editor", "Legg til gjennom planeditor"))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle(tr("Exercise", "Øvelse"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func filterChip(_ text: String, group: String) -> some View {
        Button {
            exerciseGroup = exerciseGroup == group ? "" : group
        } label: {
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(exerciseGroup == group ? .white : ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(
                    exerciseGroup == group ? ATHLTHPlanDesign.accentInk : .white,
                    in: Capsule()
                )
                .overlay {
                    Capsule().stroke(line, lineWidth: exerciseGroup == group ? 0 : 0.6)
                }
        }
        .buttonStyle(.plain)
    }

    private func planRow(title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .light))
                .foregroundStyle(champagne)
                .frame(width: 37, height: 37)
                .background(paper, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(secondary)
        }
        .padding(14)
        .librarySurface(line: line)
    }

    private func previewHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            eyebrow(subtitle.uppercased())
            Text(title)
                .font(.system(size: 30, weight: .regular, design: .serif))
                .foregroundStyle(ink)
        }
    }

    private func primaryLabel(_ title: String) -> some View {
        HStack {
            Spacer()
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "arrow.right")
        }
        .foregroundStyle(.white)
        .padding(15)
        .background(ink, in: RoundedRectangle(cornerRadius: 12))
    }

    private func sectionTitle(_ title: String) -> some View {
        eyebrow(title).padding(.top, 4)
    }

    private func eyebrow(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.5)
            .foregroundStyle(champagne)
    }

    private func emptySection(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 20, weight: .regular, design: .serif))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .librarySurface(line: line)
    }

    private func matches(_ texts: String...) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return true }
        return texts.contains { $0.localizedCaseInsensitiveContains(term) }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

private extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}

private extension View {
    func librarySurface(line: Color) -> some View {
        self
            .background(.white, in: RoundedRectangle(cornerRadius: 15))
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .stroke(line, lineWidth: 0.7)
            }
            .shadow(color: .black.opacity(0.03), radius: 8, y: 3)
    }
}
