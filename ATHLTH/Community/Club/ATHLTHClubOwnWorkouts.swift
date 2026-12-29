import SwiftUI
import Supabase

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// The athlete's own workouts, ready to be copied to a club.
enum ATHLTHClubWorkoutImport {
    struct Choice: Identifiable, Equatable {
        /// The id in Mine. Sharing the same workout again updates the copy.
        let id: UUID
        let workout: PlannedSession
        var title: String { workout.title }

        var detail: String {
            guard let minutes = workout.durationMinutes, minutes > 0 else { return workout.kind.title }
            return workout.kind.title + " · \(minutes) min"
        }
    }

    /// Only what the athlete made. Copies from others stay with their creator.
    static func choices(saved: [PlannedSession], running: [RunningWorkoutTemplate]) -> [Choice] {
        let runs = running.filter(ATHLTHPersonalSharePolicy.runningWorkout)
            .map { Choice(id: $0.id, workout: $0.plannedSession()) }
        let workouts = ATHLTHPersonalSharePolicy.savedWorkouts(saved).map { Choice(id: $0.id, workout: $0) }
        return (runs + workouts).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The recipe only: no time, place, route, gear, music or coach of the athlete.
    static func portable(_ workout: PlannedSession, library: [ExerciseLibraryEntry]) -> PlannedSession {
        var copy = ATHLTHShareDraftFactory.safeWorkout(workout, library: library)
        copy.spotifyIntervalTrack = nil
        copy.runningWorkout?.routeID = nil
        copy.runningWorkouts = copy.runningWorkouts?.map { run in
            var run = run
            run.routeID = nil
            return run
        }
        copy.workoutBlocks = copy.workoutBlocks?.map { block in
            var block = block
            block.routeID = nil
            block.spotifyTrack = nil
            block.spotifySetRestTrack = nil
            return block
        }
        return copy
    }

    static func payload(_ workout: PlannedSession) throws -> String {
        String(decoding: try JSONEncoder().encode(workout), as: UTF8.self)
    }
}

/// A coach role in the club that is valid now.
struct ATHLTHClubCoachRole: Decodable, Equatable {
    let group_id: UUID
    let starts_at: Date
    let ends_at: Date?

    func isActive(at now: Date) -> Bool {
        starts_at <= now && (ends_at.map { $0 > now } ?? true)
    }
}

private struct ATHLTHClubShareWorkoutParams: Encodable {
    let p_club: UUID
    let p_source: UUID
    let p_title: String
    let p_payload: String
}

/// Those who can add content choose which of their own workouts the club gets.
struct ATHLTHClubOwnWorkoutPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let group: CommunityGroupRecord
    /// Workouts this athlete already has in the club.
    let shared: Set<UUID>
    let onChange: @MainActor () async -> Void

    @State private var query = ""
    @State private var selected: Set<UUID> = []
    @State private var added: Set<UUID> = []
    @State private var saving = false
    @State private var failed = false

    private var choices: [ATHLTHClubWorkoutImport.Choice] {
        ATHLTHClubWorkoutImport.choices(saved: session.personalWorkoutTemplates, running: runningLibrary.customTemplates)
    }

    var body: some View {
        let all = choices
        let shown = all.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if all.isEmpty {
                        ContentUnavailableView(
                            tr("No workouts of your own yet", "Ingen egne økter ennå"),
                            systemImage: "rectangle.stack",
                            description: Text(tr("Create a workout in Library first. Workouts from others cannot be shared further.",
                                                 "Lag en økt i Bibliotek først. Økter fra andre kan ikke deles videre.")))
                    } else {
                        Text(tr("The club gets a copy. Your own workout stays as it is.",
                                "Klubben får en kopi. Din egen økt endres ikke."))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        ATHLTHLibrarySearchField(text: $query, englishPlaceholder: "Search my workouts",
                                                 norwegianPlaceholder: "Søk i mine økter")
                        LazyVStack(spacing: 10) {
                            ForEach(shown) { choice in row(choice) }
                        }
                        if shown.isEmpty {
                            Text(tr("No matching workouts.", "Ingen treff."))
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
            .navigationTitle(tr("My workouts", "Mine økter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }.disabled(saving)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !all.isEmpty { bottom }
            }
            .interactiveDismissDisabled(saving)
        }
        .tint(group.clubTheme.emerald)
    }

    private func row(_ choice: ATHLTHClubWorkoutImport.Choice) -> some View {
        let isSelected = selected.contains(choice.id)
        let inClub = shared.contains(choice.id) || added.contains(choice.id)
        return Button {
            if isSelected { selected.remove(choice.id) } else { selected.insert(choice.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: choice.workout.kind.systemImage)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 36, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(choice.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                    Text(inClub ? tr("In the club · choose to update", "Ligger i klubben · velg for å oppdatere") : choice.detail)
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
            if failed {
                Label(tr("Some workouts were not added. Check your connection and try again.",
                         "Noen økter ble ikke lagt til. Sjekk nettet og prøv igjen."), systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button { Task { await share() } } label: {
                ATHLTHClubBottomLabel(
                    title: selected.count > 1
                        ? tr("Add \(selected.count) workouts to the club", "Legg \(selected.count) økter i klubben")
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
        let picked = choices.filter { selected.contains($0.id) }
        let library = exerciseLibrary.allExercises
        saving = true
        failed = false
        for choice in picked {
            do {
                let copy = ATHLTHClubWorkoutImport.portable(choice.workout, library: library)
                try await SupabaseEnvironment.client.rpc("community_group_share_own_workout_v1",
                    params: ATHLTHClubShareWorkoutParams(
                        p_club: group.id, p_source: choice.id, p_title: String(copy.title.prefix(160)),
                        p_payload: try ATHLTHClubWorkoutImport.payload(copy))).execute()
                guard session.profile.userID == account else { saving = false; return }
                added.insert(choice.id)
                selected.remove(choice.id)
            } catch {
                failed = true
            }
        }
        await onChange()
        saving = false
        if !failed { dismiss() }
    }
}

/// A workout that someone in the club shared. Saving it makes a private copy.
struct ATHLTHClubSharedWorkoutDetail: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore

    let itemID: UUID
    let sourceID: UUID
    let title: String
    let owner: UUID
    let ownerName: String?

    @State private var workout: PlannedSession?
    @State private var failed = false

    private struct Row: Decodable { let payload: String? }

    private var isSaved: Bool {
        session.savedWorkoutTemplates.contains {
            $0.sharedSourceOwnerID == owner && $0.sharedSourceSessionID == sourceID
        }
    }

    var body: some View {
        Group {
            if social.isMarketplaceCreatorBlocked(owner) || failed {
                ContentUnavailableView(tr("Content unavailable", "Innholdet er ikke tilgjengelig"), systemImage: "books.vertical")
            } else if let workout {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let ownerName {
                            Text(tr("Shared by \(ownerName)", "Delt av \(ownerName)"))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        ATHLTHWorkoutRecipePreview(
                            title: workout.title, summary: workout.notes ?? "",
                            category: workout.workoutCategory ?? "custom", symbol: workout.kind.systemImage,
                            difficulty: nil, durationMinutes: workout.durationMinutes,
                            blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout))
                    }
                    .padding(16)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if owner != session.profile.userID { saveButton(workout) }
                }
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

    private func saveButton(_ workout: PlannedSession) -> some View {
        Button {
            guard !isSaved else { return }
            session.saveSharedWorkout(workout, sourceOwnerID: owner, sourceSessionID: sourceID)
        } label: {
            Label(isSaved ? tr("In My Workouts", "Ligger i Mine økter") : tr("Add to My Workouts", "Legg til i Mine økter"),
                  systemImage: isSaved ? "checkmark" : "square.and.arrow.down")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(ATHLTHTheme.accentDeep)
        .disabled(isSaved)
        .padding(14)
        .background(ATHLTHPlanDesign.canvas)
    }

    @MainActor private func load() async {
        guard workout == nil else { return }
        do {
            let row: Row = try await SupabaseEnvironment.client
                .from("community_group_library_items").select("payload")
                .eq("id", value: itemID).single().execute().value
            workout = try JSONDecoder().decode(PlannedSession.self, from: Data((row.payload ?? "").utf8))
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
