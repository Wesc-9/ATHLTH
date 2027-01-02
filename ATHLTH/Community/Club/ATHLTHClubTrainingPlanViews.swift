import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// The club's plan in the Training tab: which week it is, and one button that
/// puts it in the member's own calendar.
struct ATHLTHClubTrainingPlanCard: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @Environment(\.locale) private var locale
    @ObservedObject var model: ATHLTHClubTrainingPlanModel
    let group: CommunityGroupRecord

    @State private var choosing = false
    @State private var ending = false
    @State private var adding = false
    @State private var message: String?

    private var theme: CommunityClubTheme { group.clubTheme }
    private var canChoose: Bool { groups.canStartCompetition(group) }

    var body: some View {
        Group {
            if let plan = model.plan, let start = plan.start {
                card(plan, start: start)
            } else if model.loaded && canChoose {
                Button { choosing = true } label: {
                    ATHLTHClubLinkRow(
                        symbol: "calendar.badge.plus", title: tr("A training plan for the club", "Treningsplan for klubben"),
                        subtitle: tr("Several weeks that members can put in their own calendar",
                                     "Flere uker som medlemmene kan legge i sin egen kalender"))
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $choosing) { ATHLTHClubTrainingPlanPicker(model: model, group: group) }
        .confirmationDialog(tr("End the plan for the club?", "Avslutte planen for klubben?"),
                            isPresented: $ending, titleVisibility: .visible) {
            Button(tr("End the plan", "Avslutt planen"), role: .destructive) {
                Task {
                    if !(await model.set(nil, start: nil, weeks: nil, groupID: group.id)) {
                        message = tr("Could not end the plan. Try again.", "Kunne ikke avslutte planen. Prøv igjen.")
                    }
                }
            }
        } message: {
            Text(tr("Members who have it in their calendar keep it.", "Medlemmer som har den i kalenderen, beholder den."))
        }
    }

    private func card(_ plan: ATHLTHClubTrainingPlan, start: Date) -> some View {
        let week = ATHLTHClubPlanCalendar.week(start: start, now: Date())
        let end = ATHLTHClubPlanCalendar.end(start: start, weeks: plan.weeks)
        let finished = week >= plan.weeks
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                ATHLTHClubKicker(text: tr("The club's training plan", "Klubbens treningsplan"))
                Spacer()
                if canChoose {
                    Menu {
                        Button(tr("Choose another plan", "Bytt plan"), systemImage: "arrow.triangle.2.circlepath") { choosing = true }
                        Button(tr("End the plan", "Avslutt planen"), systemImage: "xmark", role: .destructive) { ending = true }
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(tr("Change the plan", "Endre planen"))
                }
            }
            NavigationLink { ATHLTHClubPlanDetail(item: plan.item) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(plan.item.title)
                            .font(.system(.title3, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .multilineTextAlignment(.leading)
                        Text(status(week: week, weeks: plan.weeks) + " · " + day(start) + " – " + day(end))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            HStack(spacing: 4) {
                ForEach(0..<plan.weeks, id: \.self) { index in
                    Capsule()
                        .fill(index <= week ? theme.emerald : theme.emerald.opacity(0.18))
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
            if hasPlan(plan, start: start, end: end) {
                Label(tr("Active in your plan", "Aktiv i planen din"), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.emerald)
                    .frame(minHeight: 44)
            } else if !finished {
                Button { Task { await add(plan, start: start) } } label: {
                    ATHLTHClubBottomLabel(title: tr("Join the plan", "Bli med på planen"),
                                          symbol: "checkmark.circle", theme: theme, busy: adding)
                }
                .buttonStyle(.plain)
                .disabled(adding)
                Text(tr("The workouts then show on Home and Training. Anyone who does not join only sees the plan inside the club.",
                        "Øktene vises da på Hjem og Trening. De som ikke blir med, ser planen bare i klubben."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Button { Task { await saveToLibrary(plan) } } label: {
                Label(tr("Save to my library", "Lagre i mitt bibliotek"), systemImage: "books.vertical")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            ATHLTHClubPlanDayBar(plan: plan, group: group, theme: theme)
            if let message {
                Text(message).font(.caption)
                    .foregroundStyle(message.contains("library") || message.contains("biblioteket ditt")
                                     ? theme.emerald : Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    private func status(week: Int, weeks: Int) -> String {
        if week < 0 { return tr("\(weeks) weeks", "\(weeks) uker") }
        if week >= weeks { return tr("Finished", "Ferdig") }
        return tr("Week \(week + 1) of \(weeks)", "Uke \(week + 1) av \(weeks)")
    }

    /// Recognised by where it came from and when it runs.
    private func hasPlan(_ plan: ATHLTHClubTrainingPlan, start: Date, end: Date) -> Bool {
        let marker = ATHLTHClubPlanSeparation.activatedTag(plan.item.catalog_id)
        return session.trainingPlans.contains { mine in
            if mine.tags.contains(marker) { return true }
            guard mine.sharedSourcePlanID == plan.item.catalog_id, let begins = mine.startDate else { return false }
            return begins >= start && begins <= end
        }
    }

    private func add(_ plan: ATHLTHClubTrainingPlan, start: Date) async {
        guard !adding else { return }
        adding = true
        message = nil
        defer { adding = false }
        let account = session.profile.userID
        do {
            let content = try await ATHLTHClubTrainingPlanModel.content(plan.item)
            guard session.signedIn, session.profile.userID == account else { return }
            let full: TrainingPlan?
            switch content {
            case .own(let own): full = own
            case .catalog(let entry):
                full = session.catalogPlan(entry, startDate: start, exerciseLibrary: exerciseLibrary.allExercises)
            }
            guard let full else {
                message = tr("The plan could not be opened.", "Planen kunne ikke åpnes.")
                return
            }
            let stable = ATHLTHClubPlanSeparation.stabilized(
                full, catalogID: plan.item.author_id == nil ? plan.item.catalog_id : nil)
            guard let rest = ATHLTHClubPlanCalendar.remaining(stable, start: start, now: Date()),
                  rest.startDate != nil else {
                message = tr("The plan could not be opened.", "Planen kunne ikke åpnes.")
                return
            }
            if let gap = overlapGap(rest) {
                message = gap
                return
            }
            if !session.activateClubPlan(rest, sourceOwnerID: plan.item.author_id, sourcePlanID: plan.item.catalog_id) {
                message = tr("The plan could not be added to your plan.",
                             "Planen kunne ikke legges inn i planen din.")
            } else {
                let ids = rest.weeks.flatMap(\.days).flatMap(\.sessions).map(\.id)
                ATHLTHClubPlanProgressSync.remember(ids, group: group.id, item: plan.item.id, user: account)
                try? await ATHLTHClubTrainingPlanModel.setProgress(
                    groupID: group.id, itemID: plan.item.id, sessionID: plan.item.id,
                    status: "following", movedTo: nil)
                if let partial = partialGap(rest) { message = partial }
            }
        } catch {
            message = tr("Could not load the plan. Try again.", "Kunne ikke hente planen. Prøv igjen.")
        }
    }

    private func joinedHost() -> TrainingPlan? {
        let hosts = session.trainingPlans.filter {
            !ATHLTHClubPlanSeparation.isHiddenFromPersonalLibrary($0)
                && !session.isTrainingPlanPaused($0.id)
                && !session.isTrainingPlanDeactivated($0.id)
        }
        if let active = session.activePlan, hosts.contains(where: { $0.id == active.id }) { return active }
        return hosts.first
    }

    private func overlapGap(_ club: TrainingPlan) -> String? {
        guard let host = joinedHost(),
              let hostStart = host.startDate, let hostEnd = session.trainingPlanEndDate(host),
              let clubStart = club.startDate, let clubEnd = session.trainingPlanEndDate(club)
        else { return nil }
        let calendar = Calendar.current
        let hostFrom = calendar.startOfDay(for: hostStart)
        let hostTo = calendar.startOfDay(for: hostEnd)
        let clubFrom = calendar.startOfDay(for: clubStart)
        let clubTo = calendar.startOfDay(for: clubEnd)
        guard clubFrom <= hostTo && hostFrom <= clubTo else {
            return tr("Your plan runs \(day(hostFrom))–\(day(hostTo)). The club plan runs \(day(clubFrom))–\(day(clubTo)). Those weeks do not overlap, so it was not added.",
                      "Planen din går \(day(hostFrom))–\(day(hostTo)). Klubbplanen går \(day(clubFrom))–\(day(clubTo)). Uken overlapper ikke, så den ble ikke lagt inn.")
        }
        return nil
    }

    private func partialGap(_ club: TrainingPlan) -> String? {
        guard let host = joinedHost(),
              let hostStart = host.startDate, let hostEnd = session.trainingPlanEndDate(host),
              let clubStart = club.startDate, let clubEnd = session.trainingPlanEndDate(club)
        else { return nil }
        let calendar = Calendar.current
        let hostFrom = calendar.startOfDay(for: hostStart)
        let hostTo = calendar.startOfDay(for: hostEnd)
        let clubFrom = calendar.startOfDay(for: clubStart)
        let clubTo = calendar.startOfDay(for: clubEnd)
        guard clubFrom < hostFrom || clubTo > hostTo else { return nil }
        return tr("Added where the weeks overlap, \(day(hostFrom))–\(day(hostTo)). Workouts outside that are not on Home or Training.",
                  "Lagt inn der ukene overlapper, \(day(hostFrom))–\(day(hostTo)). Økter utenfor det vises ikke på Hjem eller Trening.")
    }

    private func saveToLibrary(_ plan: ATHLTHClubTrainingPlan) async {
        guard !adding else { return }
        adding = true
        message = nil
        defer { adding = false }
        do {
            let content = try await ATHLTHClubTrainingPlanModel.content(plan.item)
            let full: TrainingPlan?
            switch content {
            case .own(let own): full = own
            case .catalog(let entry):
                full = session.catalogPlan(entry, startDate: plan.start ?? Date(), exerciseLibrary: exerciseLibrary.allExercises)
            }
            guard let full, session.saveClubPlanToLibrary(full) else {
                message = tr("The plan could not be saved in your library.", "Planen kunne ikke lagres i biblioteket ditt.")
                return
            }
            message = tr("Saved in your library. It is not the club's copy.",
                         "Lagret i biblioteket ditt. Det er ikke klubbens kopi.")
        } catch {
            message = tr("Could not load the plan. Try again.", "Kunne ikke hente planen. Prøv igjen.")
        }
    }
}

private struct ATHLTHClubPlanDetail: View {
    let item: ATHLTHClubPlanItem
    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var entry: TrainingPlanCatalogEntry?
    @State private var failed = false

    var body: some View {
        if let author = item.author_id {
            ATHLTHClubSharedContentDetail(itemID: item.id, sourceID: item.catalog_id, kind: .plan, title: item.title,
                                          owner: author, ownerName: groups.profileCard(for: author)?.resolvedName)
        } else if let entry {
            TrainingPlanCatalogDetailView(entry: entry)
        } else if failed {
            ContentUnavailableView(tr("Content unavailable", "Innholdet er ikke tilgjengelig"), systemImage: "books.vertical")
        } else {
            ProgressView().task {
                if case .catalog(let found)? = try? await ATHLTHClubTrainingPlanModel.content(item) {
                    entry = found
                } else if !Task.isCancelled {
                    failed = true
                }
            }
        }
    }
}

/// Choose from the club library, or make a plan first.
private struct ATHLTHClubTrainingPlanPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var settings: AppSettingsStore
    @ObservedObject var model: ATHLTHClubTrainingPlanModel
    let group: CommunityGroupRecord

    @State private var items: [ATHLTHClubPlanItem] = []
    @State private var loading = true
    @State private var selected: UUID?
    @State private var start = ATHLTHClubPlanCalendar.monday(of: Date())
    @State private var saving = false
    @State private var message: String?
    @State private var making = false
    @State private var importing = false
    @State private var personal = false
    @State private var createdPlanID: UUID?

    private var theme: CommunityClubTheme { group.clubTheme }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                    } else if items.isEmpty {
                        Text(tr("There is no plan in the club library yet. Make one, or get one from your own library.",
                                "Det ligger ingen plan i klubbiblioteket ennå. Lag en, eller hent en fra ditt eget bibliotek."))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(items) { item in
                                row(item)
                                if item.id != items.last?.id { Divider() }
                            }
                        }
                        .padding(.horizontal, 16)
                        .athlthPlanCard(radius: 24)
                        DatePicker(selection: $start, displayedComponents: .date) {
                            Text(tr("Starts in the week of", "Starter i uken fra"))
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        .datePickerStyle(.compact)
                        .tint(theme.emerald)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 56)
                        .athlthPlanCard(radius: 24)
                        Text(tr("A plan always starts on a Monday. Members choose for themselves whether to follow it.",
                                "En plan starter alltid på en mandag. Medlemmene velger selv om de vil følge den."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    other(tr("Make a new plan", "Lag ny plan"), symbol: "plus") { making = true }
                    libraryCard
                    other(tr("My plans and favorites", "Mine planer og favoritter"),
                          symbol: "star") { personal = true }
                    if let message { Text(message).font(.caption).foregroundStyle(.red) }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("The club's plan", "Klubbens plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ATHLTHClubFormButton(title: saving ? tr("Saving…", "Lagrer…") : tr("Save", "Lagre"), theme: theme,
                                         isEnabled: selected != nil && !saving, action: save)
                }
            }
            .onChange(of: start) { _, day in
                let monday = ATHLTHClubPlanCalendar.monday(of: day)
                if monday != day { start = monday }
            }
            .fullScreenCover(isPresented: $making, onDismiss: {
                guard let id = createdPlanID else { return }
                createdPlanID = nil
                Task { await keepCreatedPlan(id) }
            }) {
                ATHLTHTrainProgramComposerView(resumesDraftOnAppear: false) { createdPlanID = $0 }
            }
            .sheet(isPresented: $importing) {
                TrainingPlanLibrarySheet(onSelectEntry: { entry in
                    Task { await keepCatalogPlan(entry) }
                })
            }
            .sheet(isPresented: $personal) {
                ATHLTHClubPersonalPlansSheet(group: group) { await reload() }
            }
            .task { await reload() }
        }
        .interactiveDismissDisabled(saving)
    }

    private func row(_ item: ATHLTHClubPlanItem) -> some View {
        Button { selected = item.id } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .multilineTextAlignment(.leading)
                    Text(item.author_id.flatMap { groups.profileCard(for: $0)?.resolvedName }.map { tr("Shared by \($0)", "Delt av \($0)") }
                         ?? tr("From ATHLTH", "Fra ATHLTH"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 0)
                Image(systemName: selected == item.id ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected == item.id ? theme.emerald : ATHLTHPlanDesign.secondaryInk)
            }
            .frame(minHeight: 58)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == item.id ? .isSelected : [])
    }

    private var libraryCard: some View {
        Button { importing = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "books.vertical")
                    .font(.title3)
                    .foregroundStyle(theme.emerald)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Get from my library", "Hent fra mitt bibliotek"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(tr("Opens the training plan library. The club keeps its own copy.",
                            "Åpner treningsplanbiblioteket. Klubben beholder sin egen kopi."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(14)
            .athlthPlanCard(radius: 18)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(saving)
    }

    private func keepCreatedPlan(_ id: UUID) async {
        let plans = session.planTemplates + session.trainingPlans
        guard let plan = plans.first(where: { $0.id == id }) else {
            message = tr("The plan was saved, but it could not be put in the club.",
                         "Planen ble lagret, men den kom ikke inn i klubben.")
            return
        }
        await keepOwn(ATHLTHClubOwnItem(sourceID: plan.id, source: .plan(plan)))
    }

    private func keepOwn(_ item: ATHLTHClubOwnItem) async {
        guard session.signedIn else { return }
        let account = session.profile.userID
        do {
            let payload = try ATHLTHClubOwnContent.payload(
                item, library: exerciseLibrary.allExercises, owner: account,
                username: session.profile.username, hidesRouteEnds: settings.hideRouteStartAndEnd)
            try await ATHLTHClubOwnContent.share(item, payload: payload, club: group.id)
            guard session.profile.userID == account else { return }
            // The club keeps the copy. It does not also stay in the personal library.
            session.deleteTrainingPlan(item.sourceID)
            session.deletePlanTemplate(item.sourceID)
            await reload()
        } catch {
            message = tr("The plan could not be saved in the club. Try again.",
                         "Planen kunne ikke lagres i klubben. Prøv igjen.")
        }
    }

    private func keepCatalogPlan(_ entry: TrainingPlanCatalogEntry) async {
        guard session.signedIn else { return }
        let account = session.profile.userID
        struct Add: Encodable { let p_club: UUID; let p_kind: String; let p_catalog: UUID }
        do {
            try await SupabaseEnvironment.client.rpc(
                "community_group_add_library_item",
                params: Add(p_club: group.id, p_kind: "plan", p_catalog: entry.id)).execute()
            guard session.profile.userID == account else { return }
            await reload()
        } catch {
            message = tr("The plan could not be saved in the club. Try again.",
                         "Planen kunne ikke lagres i klubben. Prøv igjen.")
        }
    }

    private func other(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(ATHLTHPlanDesign.selectedSurface, in: .rect(cornerRadius: 14))
                .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(saving)
    }

    private func reload() async {
        do {
            let rows = try await ATHLTHClubTrainingPlanModel.library(groupID: group.id)
            items = rows
            message = nil
            if selected == nil { selected = model.plan?.item.id ?? rows.first?.id }
        } catch {
            if !Task.isCancelled { message = tr("Could not load the club library.", "Kunne ikke hente klubbiblioteket.") }
        }
        loading = false
    }

    private func save() {
        guard !saving, let item = items.first(where: { $0.id == selected }) else { return }
        saving = true
        message = nil
        Task {
            // The length is read from the plan itself.
            let weeks = try? await ATHLTHClubTrainingPlanModel.content(item).weeks
            var saved = false
            if let weeks { saved = await model.set(item, start: start, weeks: weeks, groupID: group.id) }
            saving = false
            if saved { dismiss() } else { message = tr("Could not save the plan. Try again.", "Kunne ikke lagre planen. Prøv igjen.") }
        }
    }
}

/// Favorites from the plan library, or a plan the coach made, copied into the club.
private struct ATHLTHClubPersonalPlansSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var settings: AppSettingsStore
    let group: CommunityGroupRecord
    let onChange: () async -> Void

    @State private var favoritesOnly = false
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(tr("Source", "Kilde"), selection: $favoritesOnly) {
                    Text(tr("My plans", "Mine planer")).tag(false)
                    Text(tr("Favorites", "Favoritter")).tag(true)
                }
                .pickerStyle(.segmented)
                .padding(16)
                if favoritesOnly {
                    TrainingPlanLibraryView(favoritePlansOnly: true) { entry in
                        Task { await keepCatalog(entry) }
                    }
                } else {
                    ownPlans
                }
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("My plans and favorites", "Mine planer og favoritter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }.disabled(saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .task { await favorites.refresh() }
    }

    private var ownPlans: some View {
        let plans = ATHLTHClubOwnContent.plans(session.planTemplates + session.trainingPlans,
                                              owner: session.profile.userID)
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
                if plans.isEmpty {
                    ContentUnavailableView(tr("No plans of your own yet", "Ingen egne planer ennå"),
                                           systemImage: "calendar",
                                           description: Text(tr("Make one, or switch to favorites.",
                                                                "Lag en, eller bytt til favoritter.")))
                } else {
                    ForEach(plans) { item in
                        Button { Task { await keepOwn(item) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.subheadline.weight(.semibold))
                                    Text(item.detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }
                                Spacer()
                                Image(systemName: "plus.circle").foregroundStyle(group.clubTheme.emerald)
                            }
                            .padding(14)
                            .athlthPlanCard(radius: 16)
                        }
                        .buttonStyle(.plain)
                        .disabled(saving)
                    }
                }
            }
            .padding(16)
        }
    }

    private func keepOwn(_ item: ATHLTHClubOwnItem) async {
        guard !saving, session.signedIn else { return }
        saving = true
        problem = nil
        defer { saving = false }
        let account = session.profile.userID
        do {
            let payload = try ATHLTHClubOwnContent.payload(
                item, library: exerciseLibrary.allExercises, owner: account,
                username: session.profile.username, hidesRouteEnds: settings.hideRouteStartAndEnd)
            try await ATHLTHClubOwnContent.share(item, payload: payload, club: group.id)
            guard session.profile.userID == account else { return }
            await onChange()
            dismiss()
        } catch {
            problem = tr("The plan could not be saved in the club. Try again.",
                         "Planen kunne ikke lagres i klubben. Prøv igjen.")
        }
    }

    private func keepCatalog(_ entry: TrainingPlanCatalogEntry) async {
        guard !saving, session.signedIn else { return }
        saving = true
        problem = nil
        defer { saving = false }
        let account = session.profile.userID
        struct Add: Encodable { let p_club: UUID; let p_kind: String; let p_catalog: UUID }
        do {
            try await SupabaseEnvironment.client.rpc(
                "community_group_add_library_item",
                params: Add(p_club: group.id, p_kind: "plan", p_catalog: entry.id)).execute()
            guard session.profile.userID == account else { return }
            await onChange()
            dismiss()
        } catch {
            problem = tr("The plan could not be saved in the club. Try again.",
                         "Planen kunne ikke lagres i klubben. Prøv igjen.")
        }
    }
}
