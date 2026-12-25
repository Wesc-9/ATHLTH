import SwiftUI

/// A searchable workout index with a native system inspector, not an
/// invented cloud-backed history. Empty HealthKit reads remain ambiguous.
struct ATHLTHStudioHistoryView: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @State private var recordingProjection = ATHLTHRecordedWorkoutProjection()

    private var recordings: [WorkoutSummary] {
        recordingProjection.recordings(session: session, health: health, strength: strength, phone: phone)
    }
    let onInspect: (WorkoutSummary) -> Void
    @State private var searchText = ""
    @State private var showsFullReplay = false
    @State private var inspectedID: UUID?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @SceneStorage("athlth.studio.history.period") private var period = 0
    @State private var activityFilter = ""
    @State private var compared: [WorkoutSummary] = []
    @State private var comparisonMessage: String?
    @State private var showingWorkoutLab = false
    private struct SearchKey: Equatable {
        let query: String
        let norwegian: Bool
        let locale: String
        let timeZone: String
        let calendar: Calendar.Identifier
        let workouts: [WorkoutSummary]
        let period: Int
        let activity: String
        let day: Date
    }
    @State private var sortedMemo = ATHLTHProjectionMemo<[WorkoutSummary], [WorkoutSummary]>()
    @State private var searchMemo = ATHLTHProjectionMemo<SearchKey, [WorkoutSummary]>()

    private func activityLabel(_ raw: String) -> String {
        guard let activity = WorkoutActivity(rawValue: raw) else { return raw }
        return HomeCompletedWorkoutPresentation.title(for: activity)
    }

    private var workouts: [WorkoutSummary] {
        let source = recordings
        let ordered = sortedMemo.value(for: source) {
            source.sorted { $0.startDate > $1.startDate }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = Calendar.current.startOfDay(for: Date())
        let key = SearchKey(query: query, norwegian: ATHLTHLocalization.isNorwegian, locale: Locale.current.identifier,
                            timeZone: TimeZone.current.identifier,
                            calendar: Calendar.current.identifier, workouts: ordered,
                            period: period, activity: activityFilter, day: day)
        return searchMemo.value(for: key) {
            let start = period > 0 ? Calendar.current.date(byAdding: .day, value: 1 - period, to: day) : nil
            return ordered.filter { workout in
                (start.map { date in workout.startDate >= date } ?? true)
                && (activityFilter.isEmpty || workout.activity.rawValue == activityFilter)
                && (query.isEmpty || workout.activity.rawValue.localizedCaseInsensitiveContains(query)
                    || workout.studioActivityTitle.localizedCaseInsensitiveContains(query)
                    || workout.startDate.athlthText(date: .abbreviated, time: .omitted).localizedCaseInsensitiveContains(query))
            }
        }
    }

    var body: some View {
        let visibleWorkouts = workouts
        GeometryReader { geometry in
            let wide = ATHLTHStudioWorkspaceLayout.usesDetailRail(width: geometry.size.width, accessibility: dynamicTypeSize.isAccessibilitySize) && !showsFullReplay
            HStack(spacing: 0) {
                historyIndex(visibleWorkouts, inline: wide)
                    .frame(width: wide ? min(420, geometry.size.width * 0.41) : geometry.size.width)
                if wide {
                    Divider()
                    historyInspector(visibleWorkouts)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(ATHLTHTrainDesign.canvas)
    }

    private func historyIndex(_ visibleWorkouts: [WorkoutSummary], inline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: "Workout history", norwegian: "Treningshistorikk"
                    ))
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    Text(ATHLTHLocalization.choose(
                        english: "Select a workout to inspect the recording and, on iOS 27+, native heart-rate zones.",
                        norwegian: "Velg en økt for detaljer og, fra iOS 27, Apples registrerte pulssoner."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showsFullReplay.toggle()
                } label: {
                    Label(
                        showsFullReplay
                            ? ATHLTHLocalization.choose(english: "Zone inspector", norwegian: "Soneoversikt")
                            : "ATHLTH Replay",
                        systemImage: showsFullReplay ? "heart.text.square" : "point.topleft.down.curvedto.point.bottomright.up"
                    )
                }
                .buttonStyle(.bordered)
                Text("\(visibleWorkouts.count)").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 25)

            if !showsFullReplay {
                HStack(spacing: 8) {
                    Picker(ATHLTHLocalization.choose(english: "Period", norwegian: "Periode"), selection: $period) {
                        Text(ATHLTHLocalization.choose(english: "All", norwegian: "Alle")).tag(0)
                        Text("7").tag(7)
                        Text("30").tag(30)
                        Text("90").tag(90)
                    }
                    .pickerStyle(.segmented)
                    Menu {
                        Button(ATHLTHLocalization.choose(english: "All activities", norwegian: "Alle aktiviteter")) { activityFilter = "" }
                        ForEach(Array(Set(recordings.map { $0.activity.rawValue })).sorted(), id: \.self) { activity in
                            Button(activityLabel(activity)) { activityFilter = activity }
                        }
                    } label: {
                        Label(activityFilter.isEmpty ? ATHLTHLocalization.choose(english: "Activity", norwegian: "Aktivitet") : activityLabel(activityFilter),
                              systemImage: "line.3.horizontal.decrease.circle")
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
            }
            if compared.count == 2 && !showsFullReplay && !inline {
                comparisonSection
                    .padding(.horizontal, 24)
            }

            if showsFullReplay {
                // Existing rich workout replay includes maps, completed
                // workout history and strength entries beyond Health summaries.
                WorkoutHistoryView()
            } else {
            List(visibleWorkouts) { workout in
                HStack(spacing: 10) {
                    Button {
                        if inline { inspectedID = workout.id }
                        else { onInspect(workout) }
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: "figure.mixed.cardio")
                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(workout.studioActivityTitle).font(.headline)
                                Text(workout.startDate.athlthText(
                                    date: .abbreviated, time: .shortened
                                ))
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Text(workout.studioDurationText)
                                .foregroundStyle(.secondary)
                            if let km = workout.distanceKilometers {
                                Text(ATHLTHMetricText.kilometers(km))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 85, alignment: .trailing)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(inline && inspectedID == workout.id ? .isSelected : [])

                    Button {
                        toggleCompare(workout)
                    } label: {
                        Label(
                            compared.contains(where: { $0.id == workout.id })
                                ? ATHLTHLocalization.choose(
                                    english: "Selected", norwegian: "Valgt"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "Compare", norwegian: "Sammenlign"
                                ),
                            systemImage: compared.contains(where: { $0.id == workout.id })
                                ? "checkmark.circle.fill" : "plus.circle"
                        )
                        .labelStyle(.iconOnly)
                        .accessibilityLabel(compared.contains(where: { $0.id == workout.id })
                            ? ATHLTHLocalization.choose(english: "Remove from comparison", norwegian: "Fjern fra sammenligning")
                            : ATHLTHLocalization.choose(english: "Compare workout", norwegian: "Sammenlign økt"))
                    }
                    .buttonStyle(.bordered)
                    .tint(ATHLTHTrainDesign.bronze)
                    .accessibilityIdentifier("athlth-ipad-history-compare")
                }
                .listRowBackground(inline && inspectedID == workout.id ? ATHLTHTrainDesign.bronze.opacity(0.15) : ATHLTHTrainDesign.paper)
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: ATHLTHLocalization.choose(
                english: "Search workout type or date", norwegian: "Søk på aktivitet eller dato"
            ))
            }
        }
        .background(ATHLTHTrainDesign.canvas)
        .onChange(of: session.profile.userID) { _, _ in
            clearHistorySelection()
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn { clearHistorySelection() }
        }
        .sheet(isPresented: $showingWorkoutLab) {
            if compared.count == 2 {
                ATHLTHStudioWorkoutComparisonLabView(workouts: compared)
                    .presentationDetents([.large])
            }
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Cannot compare these workouts",
                norwegian: "Kan ikke sammenligne disse øktene"
            ),
            isPresented: Binding(
                get: { comparisonMessage != nil },
                set: { if !$0 { comparisonMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { comparisonMessage = nil }
        } message: {
            Text(comparisonMessage ?? "")
        }
    }

    private func clearHistorySelection() {
        inspectedID = nil
        compared.removeAll()
        showingWorkoutLab = false
        comparisonMessage = nil
        searchText = ""
        activityFilter = ""
    }

    @ViewBuilder
    private func historyInspector(_ visibleWorkouts: [WorkoutSummary]) -> some View {
        VStack(spacing: 0) {
            if compared.count == 2 {
                comparisonSection.padding(16)
            }
            if let workout = visibleWorkouts.first(where: { $0.id == inspectedID }) {
                ATHLTHStudioWorkoutInspectionView(workout: workout)
                    .id(workout.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("athlth-ipad-history-inspector")
            } else {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(english: "Select a workout", norwegian: "Velg en økt"),
                    systemImage: "chart.xyaxis.line",
                    description: Text(ATHLTHLocalization.choose(english: "Recorded details appear here.", norwegian: "Registrerte øktdetaljer vises her."))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func toggleCompare(_ workout: WorkoutSummary) {
        if let index = compared.firstIndex(where: { $0.id == workout.id }) {
            compared.remove(at: index)
            return
        }
        if let first = compared.first,
           first.activity.rawValue != workout.activity.rawValue {
            comparisonMessage = ATHLTHLocalization.choose(
                english: "Choose two workouts of the same activity for a meaningful comparison.",
                norwegian: "Velg to økter med samme aktivitet for en meningsfull sammenligning."
            )
            return
        }
        // A third selection replaces the oldest: never a confusing 3-way
        // comparison hidden in a two-column iPad interface.
        if compared.count == 2 { compared.removeFirst() }
        compared.append(workout)
    }

    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "SIDE-BY-SIDE COMPARISON",
                        norwegian: "SAMMENLIGN ØKTER"
                    ),
                    systemImage: "rectangle.split.2x1"
                )
                .font(.caption.weight(.bold))
                .tracking(1)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                Spacer(minLength: 4)
                Button {
                    showingWorkoutLab = true
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Workout Lab", norwegian: "Øktlaboratorium"
                        ),
                        systemImage: "chart.xyaxis.line"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainDesign.ink)
                .accessibilityIdentifier("athlth-ipad-open-workout-lab")
                Button {
                    compared = []
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Clear", norwegian: "Tøm"
                        ),
                        systemImage: "xmark"
                    )
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(compared) { workout in
                        comparisonCard(workout)
                    }
                }
                VStack(spacing: 10) {
                    ForEach(compared) { workout in
                        comparisonCard(workout)
                    }
                }
            }
            Text(ATHLTHLocalization.choose(
                english: "Duration, distance and pace reflect recorded workout summaries; they are not predicted performance values.",
                norwegian: "Varighet, distanse og tempo kommer fra registrerte økter, ikke forventet prestasjon."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(17)
        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 19))
        .overlay {
            RoundedRectangle(cornerRadius: 19)
                .stroke(ATHLTHTrainDesign.rule.opacity(0.65))
        }
        .accessibilityIdentifier("athlth-ipad-workout-comparison")
    }

    private func comparisonCard(_ workout: WorkoutSummary) -> some View {
        let km = workout.distanceKilometers
        let pace: String = {
            guard let km, km >= 0.25,
                  workout.duration.isFinite, workout.duration > 0 else { return "—" }
            let secondsPerKm = workout.duration / km
            guard secondsPerKm.isFinite, (120...3_600).contains(secondsPerKm)
            else { return "—" }
            let rounded = Int(secondsPerKm.rounded())
            return String(format: "%d:%02d /km", rounded / 60, rounded % 60)
        }()
        return VStack(alignment: .leading, spacing: 9) {
            Text(workout.startDate.athlthText(
                date: .abbreviated, time: .shortened
            ))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHTrainDesign.ink)
            Text(workout.studioActivityTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            metric(
                ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"),
                value: workout.studioDurationText
            )
            metric(
                ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                value: km.map { ATHLTHMetricText.kilometers($0, digits: 2) } ?? "—"
            )
            metric(
                ATHLTHLocalization.choose(english: "Average pace", norwegian: "Snittempo"),
                value: pace
            )
            Button {
                onInspect(workout)
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Open workout", norwegian: "Åpne økten"
                    ),
                    systemImage: "arrow.up.right"
                )
                .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHTrainDesign.canvas,
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .monospacedDigit()
        }
        .font(.subheadline)
    }
}
