import SwiftUI
import Supabase

/// Direct detail and safe metadata editing for independently scheduled
/// workouts. This never converts a standalone workout into a plan workout
/// and never starts a new activity merely by opening its details.
struct ATHLTHStudioStandaloneWorkoutDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore

    let workoutID: UUID
    var onStartSharedWorkout: ((PlannedSession, WorkoutCaptureDevice) -> Void)? = nil
    var onStartIndividualWorkout: ((PlannedSession) -> Void)? = nil
    var onResumeIndividualWorkout: ((PlannedSession) -> Void)? = nil
    @State private var exercisesExpanded = false
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @State private var showingCheckIn = false
    @State private var showingLobby = false
    @State private var dailyEntry: RecoverySorenessEntry?
    private var shared: Bool { workout.map(ATHLTHStudioSharedWorkoutStatus.isShared) ?? false }

    @State private var editing = false
    @State private var original: PlannedSession?
    @State private var title = ""
    @State private var scheduledDate = Date.now
    @State private var minutes = 45
    @State private var hasDuration = true
    @State private var notes = ""
    @State private var warning: String?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var workout: PlannedSession? {
        session.standalonePlannedSessions.first { $0.id == workoutID }
    }

    private var isFutureOrToday: Bool {
        guard let date = workout?.scheduledStart else { return false }
        return Calendar.current.startOfDay(for: date) >=
            Calendar.current.startOfDay(for: .now)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let workout {
                    VStack(alignment: .leading, spacing: 18) {
                        heading(workout)
                        if editing {
                            editForm
                        } else {
                            overview(workout)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                } else {
                    ContentUnavailableView(
                        tr("Workout no longer available", "Økten finnes ikke lenger"),
                        systemImage: "calendar.badge.exclamationmark",
                        description: Text(tr(
                            "The independent planned workout was removed or updated.",
                            "Den frittstående økten er fjernet eller endret."
                        ))
                    )
                }
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let workout, !editing, session.recordedTimes(for: workout.id)?.endedAt != nil {
                    ATHLTHCalendarRecordedResult(workout: workout, confirmedComplete: true).padding(16).background(ATHLTHStudioStyle.canvas)
                } else if let workout, !editing, !shared, workout.cancelledAt == nil,
                          ATHLTHStructuredCaptureAdmission.activeWorkoutID == workout.id, let onResumeIndividualWorkout {
                    Button { onResumeIndividualWorkout(workout) } label: {
                        Label("Fortsett økt", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 46)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHStudioStyle.ink).padding(16).background(ATHLTHStudioStyle.canvas)
                } else if let workout, !editing, !shared, workout.cancelledAt == nil, !workout.isExplicitRestDay,
                   session.recordedTimes(for: workout.id) == nil, let onStartIndividualWorkout {
                    Button { dismiss(); onStartIndividualWorkout(workout) } label: {
                        Label("Start økt", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 46)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHStudioStyle.ink)
                    .padding(16).background(ATHLTHStudioStyle.canvas)
                }
            }
            .background(ATHLTHStudioStyle.canvas.ignoresSafeArea())
            .navigationTitle(tr("Workout details", "Øktdetaljer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let workout, !shared, isFutureOrToday, !editing, workout.cancelledAt == nil {
                        Button(tr("Edit", "Rediger")) { beginEdit() }
                    } else { Button(tr("Close", "Lukk")) { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if editing {
                        Button(tr("Save", "Lagre")) { save() }.fontWeight(.semibold)
                    } else { Button(tr("Done", "Ferdig")) { dismiss() } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: session.profile.userID) { reloadCheckIn() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.dailyCheckInDidUpdate"))) { _ in reloadCheckIn() }
        .sheet(isPresented: $showingCheckIn) {
            NavigationStack { RecoverySorenessLogView(store: RecoverySorenessStore(accountID: session.profile.userID)) }
        }
        .sheet(isPresented: $showingLobby) {
            if let workout {
                PlannedWorkoutLobbyView(workout: workout, onStartWorkout: onStartSharedWorkout)
                    .presentationDetents([.large])
            }
        }
        .alert(
            tr("Workout not saved", "Økten ble ikke lagret"),
            isPresented: Binding(
                get: { warning != nil },
                set: { if !$0 { warning = nil } }
            )
        ) {
            Button("OK", role: .cancel) { warning = nil }
        } message: {
            Text(warning ?? "")
        }
    }

    private func heading(_ workout: PlannedSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    shared ? tr("SHARED WORKOUT", "FELLESØKT") : tr("INDEPENDENT WORKOUT", "FRITTSTÅENDE ØKT"),
                    systemImage: workout.kind.systemImage
                )
                .font(.caption.weight(.semibold))
                .tracking(1.0)
                .foregroundStyle(ATHLTHStudioStyle.gold)
                Spacer()
            }
            Text(workout.title)
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .foregroundStyle(ATHLTHStudioStyle.ink)
                .fixedSize(horizontal: false, vertical: true)

            if let start = workout.scheduledStart {
                Label(
                    start.athlthText(date: .complete, time: .shortened),
                    systemImage: "calendar"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Text(shared ? tr("Train Together", "Tren sammen") : tr(
                "Scheduled separately from training programs",
                "Planlagt utenfor treningsprogrammene"
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
    }

    private func overview(_ workout: PlannedSession) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if shared {
                ATHLTHStudioSharedWorkoutStatus(workout: workout, showsPeople: true)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 20))
                Button { showingLobby = true } label: {
                    Label(tr("Open lobby", "Åpne lobby"), systemImage: "person.2")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).tint(ATHLTHStudioStyle.gold)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
                summaryMetric(title: tr("Activity", "Aktivitet"), value: workout.kind.title, symbol: workout.kind.systemImage)
                summaryMetric(title: tr("Duration", "Varighet"), value: ATHLTHPlannedWorkoutPresentation.duration(for: workout) ?? "—", symbol: "clock")
                summaryMetric(title: tr("Distance / format", "Distanse / format"),
                    value: workout.targetDistanceKilometers.map { ATHLTHMetricText.kilometers($0) }
                        ?? (shared ? tr("Train Together", "Tren sammen") : tr("Individual", "Egen økt")), symbol: "map")
                if let start = workout.scheduledStart, Calendar.current.isDateInToday(start) {
                    Button { showingCheckIn = true } label: {
                        summaryMetric(title: tr("Check-in", "Innsjekk"), value: dailyEntry == nil ? tr("Check in", "Sjekk inn") : tr("Completed", "Registrert"),
                                      symbol: dailyEntry == nil ? "heart.text.square" : "checkmark.circle.fill")
                    }.buttonStyle(.plain)
                }
            }

            let routeIDs = ([workout.routeID].compactMap { $0 } + workout.resolvedWorkoutBlocks.compactMap(\.routeID))
            let routes = routeIDs.reduce(into: [TrainingRoute]()) { result, id in
                if let route = session.workoutRoutes.first(where: { $0.id == id || $0.sharedSourceRouteID == id }),
                   !result.contains(where: { $0.id == route.id }) { result.append(route) }
            }
            ForEach(routes) { route in
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("Route", "Rute")).font(.headline)
                    RouteMapSnapshotThumbnail(route: route, height: 250)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                    Text(route.title).font(.headline)
                    Text(ATHLTHMetricText.kilometers(route.distanceKilometers)).font(.subheadline).foregroundStyle(.secondary)
                }.padding(18).background(.white, in: RoundedRectangle(cornerRadius: 20))
            }
            if !routeIDs.isEmpty && routes.isEmpty {
                Label(tr("Route map not available yet", "Rutekart ikke tilgjengelig ennå"), systemImage: "map")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            let blocks = workout.resolvedWorkoutBlocks.isEmpty
                ? ATHLTHUnifiedWorkout.editorBlocks(from: workout) : workout.resolvedWorkoutBlocks
            let illustrated = blocks.compactMap { block in
                ATHLTHExerciseReferenceResolver.resolve(block, in: exerciseLibrary.allExercises)
            }
            if !illustrated.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Exercises", "Øvelser")).font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
                        ForEach(Array(illustrated.enumerated()), id: \.offset) { _, entry in
                            VStack(alignment: .leading, spacing: 6) {
                                ExerciseArtwork(entry: entry, size: 108)
                                    .frame(maxWidth: .infinity)
                                Text(exerciseLibrary.localizedExerciseName(entry)).font(.caption.weight(.medium))
                                    .lineLimit(2)
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                .background(ATHLTHStudioStyle.canvas, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.padding(18).background(.white, in: RoundedRectangle(cornerRadius: 20))
            }
            ATHLTHTrainTogetherSurface {
                DisclosureGroup(isExpanded: $exercisesExpanded) {
                    ATHLTHLobbyExerciseCard(workout: workout, routes: session.workoutRoutes) { EmptyView() }
                } label: { Label("Øvelser og deløkter", systemImage: "list.bullet.rectangle").font(.headline) }
            }

            if let notes = workout.notes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Notes", "Notater"))
                        .font(.headline)
                        .foregroundStyle(ATHLTHStudioStyle.ink)
                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(19)
                .background(.white, in: RoundedRectangle(cornerRadius: 20))
            }

            Text(tr(
                "Opening workout details does not start a workout or mark it completed.",
                "Åpning av øktdetaljer starter ikke økten og markerer den ikke som fullført."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func reloadCheckIn() {
        dailyEntry = session.signedIn ? RecoverySorenessStore(accountID: session.profile.userID).todayEntry : nil
    }

    private func summaryMetric(
        title: String,
        value: String,
        symbol: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(ATHLTHStudioStyle.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .padding(13)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }

    private var editForm: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text(tr("Edit planned details", "Rediger planlagte detaljer"))
                .font(.headline)
                .foregroundStyle(ATHLTHStudioStyle.ink)

            TextField(tr("Workout name", "Navn på økten"), text: $title)
                .textFieldStyle(.roundedBorder)

            DatePicker(
                tr("Scheduled date and time", "Planlagt dato og tidspunkt"),
                selection: $scheduledDate,
                displayedComponents: [.date, .hourAndMinute]
            )

            Toggle(tr("Planned duration", "Planlagt varighet"), isOn: $hasDuration)
            if hasDuration {
                Stepper(value: $minutes, in: 5...360, step: 5) {
                    Text("\(minutes) min")
                }
            }

            Text(tr("Notes", "Notater"))
                .font(.subheadline.weight(.medium))
            TextEditor(text: $notes)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 90)
                .padding(8)
                .background(
                    ATHLTHStudioStyle.canvas,
                    in: RoundedRectangle(cornerRadius: 12)
                )

            if let original, !original.resolvedWorkoutBlocks.isEmpty ||
                !original.exercises.isEmpty {
                Label(tr(
                    "Intervals, exercises and sets are preserved exactly as saved.",
                    "Intervaller, øvelser og sett beholdes slik de er lagret."
                ), systemImage: "checkmark.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    save()
                } label: {
                    Label(tr("Save", "Lagre"), systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHStudioStyle.ink)
                .keyboardShortcut("s", modifiers: .command)

                Button(tr("Cancel", "Avbryt")) {
                    editing = false
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(20)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
    }

    private func beginEdit() {
        guard isFutureOrToday, let workout else { return }
        original = workout
        title = workout.title
        scheduledDate = workout.scheduledStart ?? .now
        hasDuration = workout.durationMinutes != nil
        minutes = min(max(workout.durationMinutes ?? 45, 5), 360)
        notes = workout.notes ?? ""
        editing = true
    }

    private func save() {
        guard let previous = original,
              let current = workout,
              current == previous else {
            warning = tr(
                "This workout changed elsewhere. Close and reopen it to avoid overwriting newer edits.",
                "Økten er endret et annet sted. Lukk og åpne den på nytt for å unngå å overskrive nyere endringer."
            )
            return
        }

        let proposed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !proposed.isEmpty,
              proposed.count <= 120,
              Calendar.current.startOfDay(for: scheduledDate) >=
                Calendar.current.startOfDay(for: .now) else {
            warning = tr(
                "Enter a name (up to 120 characters) and a date that is today or later.",
                "Oppgi et navn på høyst 120 tegn og en dato som er i dag eller senere."
            )
            return
        }

        var update = current
        update.title = proposed
        update.scheduledStart = scheduledDate
        update.durationMinutes = hasDuration ? minutes : nil
        let cleaned = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        update.notes = cleaned.isEmpty ? nil : cleaned
        session.updateStandalonePlannedSession(update)

        original = update
        editing = false
    }
}


/// Read the actual shared draft revision rather than inferring approval
/// from the calendar's planned flag. Missing data never implies approval.
struct ATHLTHStudioSharedWorkoutStatus: View {
    let workout: PlannedSession
    var showsPeople = false
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var approval: ATHLTHStudioApprovalReader.Snapshot?
    private var source: UUID { workout.sharedSourceSessionID ?? workout.id }
    static func isShared(_ workout: PlannedSession) -> Bool {
        workout.trainTogetherMode != nil || workout.invitedPartnerID != nil || workout.sharedSourceSessionID != nil
    }
    private var currentApproval: ATHLTHStudioApprovalReader.Snapshot? {
        guard session.signedIn, approval?.account == session.profile.userID, approval?.source == source else { return nil }
        return approval
    }
    private var draft: ATHLTHStudioApprovalReader.DraftStatus? { currentApproval?.draft }
    private var live: SocialWorkoutSessionRecord? {
        guard session.signedIn, currentApproval != nil else { return nil }
        return social.workoutSessions.filter { $0.invitePayload?.workout.id == source }
            .max(by: { $0.createdAt < $1.createdAt })
    }
    private var people: [SocialWorkoutParticipantRecord] {
        guard let live else { return [] }
        return social.workoutParticipants.filter { $0.sessionID == live.id }
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var status: (String, String, Color) {
        if workout.cancelledAt != nil || currentApproval?.withdrawn == true || live?.status == .cancelled { return (tr("Cancelled", "Avlyst"), "xmark.circle", .red) }
        if live?.status == .completed { return (tr("Completed", "Fullført"), "checkmark.circle", .secondary) }
        if let draft {
            if draft.bothApproved {
                if currentApproval?.paceGate == "ready" { return (tr("Workout approved", "Økt godkjent"), "checkmark.circle", .green) }
                if currentApproval?.paceGate == "unavailable" { return (tr("Pace approval not confirmed", "Tempogodkjenning ikke bekreftet"), "clock", .orange) }
                return (tr("Waiting for pace approval", "Venter på avklaring av måltempo"), "clock", .orange)
            }
            if draft.proposedStart != nil { return (tr("Waiting for time approval", "Venter på godkjenning av tidspunkt"), "clock", .orange) }
            return (tr("Waiting for approval", "Venter på godkjenning"), "clock", .orange)
        }
        if currentApproval?.failed == true { return (tr("Status unavailable", "Status ikke tilgjengelig"), "clock", .orange) }
        if people.contains(where: { $0.state == .declined }) { return (tr("Invitation declined", "Invitasjon avvist"), "xmark.circle", .red) }
        if people.contains(where: { $0.state == .invited }) { return (tr("Waiting for approval", "Venter på godkjenning"), "clock", .orange) }
        if currentApproval != nil && people.count > 1 && people.allSatisfy({ $0.state == .accepted || $0.state == .creator }) {
            return (tr("Invitation accepted", "Invitasjon godtatt"), "checkmark.circle", .green)
        }
        return (tr("Approval not confirmed", "Godkjenning ikke bekreftet"), "clock", .orange)
    }
    var body: some View {
        if Self.isShared(workout) {
            VStack(alignment: .leading, spacing: 8) {
                Label(status.0, systemImage: status.1).font(showsPeople ? .headline : .caption.weight(.semibold)).foregroundStyle(status.2)
                if showsPeople, let draft {
                    Text("\((draft.ownerApproved ? 1 : 0) + (draft.partnerApproved ? 1 : 0))/2 " + tr("approved", "har godkjent")).font(.caption).foregroundStyle(.secondary)
                    Label(draft.isPhysical ? tr("Together in person", "Fysisk sammen") : tr("Separate locations", "Hver for dere"), systemImage: "person.2").font(.subheadline)
                    ForEach([draft.ownerID, draft.partnerID], id: \.self) { id in
                        HStack {
                            Text(id == session.profile.userID ? tr("You", "Du") : social.profile(for: id)?.resolvedName ?? tr("Training partner", "Treningspartner"))
                            Spacer()
                            let approved = id == draft.ownerID ? draft.ownerApproved : draft.partnerApproved
                            Text(approved ? tr("Approved", "Godkjent") : tr("Waiting", "Venter")).foregroundStyle(approved ? Color.green : Color.orange)
                        }.font(.subheadline)
                    }
                } else if showsPeople {
                    ForEach(people) { person in
                        HStack {
                            Text(person.displayNameSnapshot)
                            Spacer()
                            Text(person.state == .invited ? tr("Waiting", "Venter") : person.state == .declined ? tr("Declined", "Avvist") : tr("Accepted", "Godtatt"))
                        }.font(.subheadline)
                    }
                }
            }
            .task(id: "\(source)-\(session.profile.userID)-\(scenePhase == .active)") {
                guard session.signedIn, scenePhase == .active else { return }
                let account = session.profile.userID
                if approval?.account != account || approval?.source != source { approval = nil }
                while !Task.isCancelled {
                    let result = await ATHLTHStudioApprovalReader.shared.load(account: account, source: source)
                    guard !Task.isCancelled, account == session.profile.userID else { return }
                    approval = result
                    do { try await Task.sleep(for: .seconds(20)) } catch { return }
                }
            }
        }
    }
}


/// Presentation-only, bounded and owner-scoped. Launch authorization must
/// always re-read the server; cached calendar status cannot start a recorder.
@MainActor
private final class ATHLTHStudioApprovalReader {
    static let shared = ATHLTHStudioApprovalReader()
    struct DraftStatus: Sendable {
        let ownerID: UUID
        let partnerID: UUID
        let ownerApproved: Bool
        let partnerApproved: Bool
        let bothApproved: Bool
        let isPhysical: Bool
        let proposedStart: Double?
    }
    struct Snapshot: Sendable {
        let account: UUID
        let source: UUID
        let draft: DraftStatus?
        let paceGate: String?
        let failed: Bool
        let withdrawn: Bool
        let fetchedAt: Date
    }
    private var owner: UUID?
    private var cache: [UUID: Snapshot] = [:]
    private var inFlight: [UUID: Task<Snapshot, Never>] = [:]

    func load(account: UUID, source: UUID) async -> Snapshot? {
        guard SupabaseEnvironment.client.auth.currentUser?.id == account else { return nil }
        if owner != account {
            for task in inFlight.values { task.cancel() }
            inFlight.removeAll()
            cache.removeAll()
            owner = account
        }
        if let cached = cache[source], Date().timeIntervalSince(cached.fetchedAt) < 15 { return cached }
        if let existing = inFlight[source] {
            let result = await existing.value
            return owner == account && SupabaseEnvironment.client.auth.currentUser?.id == account ? result : nil
        }
        let task = Task { @MainActor in
            let store = TrainTogetherLiveDraftStore()
            await store.refresh(source)
            let draft = !Task.isCancelled && SupabaseEnvironment.client.auth.currentUser?.id == account &&
                store.errorMessage == nil ? store.draft : nil
            let status = draft.map {
                DraftStatus(ownerID: $0.ownerID, partnerID: $0.partnerID,
                    ownerApproved: $0.ownerApproved, partnerApproved: $0.partnerApproved,
                    bothApproved: $0.bothApproved, isPhysical: $0.isPhysical, proposedStart: $0.proposedStart)
            }
            var pace: String?
            if draft?.bothApproved == true {
                pace = (try? await ATHLTHLobbyPaceGate.load(source))?.rawValue ?? "unavailable"
            }
            return Snapshot(account: account, source: source, draft: status,
                paceGate: pace, failed: store.errorMessage != nil,
                withdrawn: store.isWithdrawn(source), fetchedAt: Date())
        }
        inFlight[source] = task
        let result = await task.value
        guard !task.isCancelled, owner == account,
              SupabaseEnvironment.client.auth.currentUser?.id == account else { return nil }
        inFlight[source] = nil
        cache[source] = result
        if cache.count > 64 {
            let oldest = cache.sorted { $0.value.fetchedAt < $1.value.fetchedAt }.prefix(cache.count - 64)
            for entry in oldest { cache.removeValue(forKey: entry.key) }
        }
        return result
    }
}
