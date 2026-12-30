import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

private struct ATHLTHClubExerciseName {
    /// The name in the athlete's language, when the library knows the exercise.
    @MainActor static func text(_ id: UUID?, library: ExerciseLibraryStore) -> String? {
        guard let id else { return nil }
        return library.entry(withID: id).map { library.localizedExerciseName($0) }
            ?? tr("One exercise", "Én øvelse")
    }
}

/// Makes a member a coach, or changes the role: what they coach and how long.
struct ATHLTHClubCoachEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let group: CommunityGroupRecord
    let userID: UUID
    /// The role that is being changed, or nil for a new one.
    let existing: ATHLTHClubCoach?
    let onDone: @MainActor () async -> Void

    @State private var exerciseID: UUID?
    @State private var exerciseName = ""
    @State private var startsLater = false
    @State private var starts = Date()
    @State private var length: ATHLTHClubCoachLength = .open
    @State private var customEnd = Date().addingTimeInterval(30 * 86_400)
    @State private var choosingExercise = false
    @State private var askingToEnd = false
    @State private var saving = false
    @State private var problem: String?
    @State private var ready = false

    private var theme: CommunityClubTheme { group.clubTheme }
    private var profile: SocialProfileCard? { groups.profileCard(for: userID) }
    private var name: String { profile?.resolvedName ?? tr("Club member", "Klubbmedlem") }
    private var start: Date {
        if startsLater { return starts }
        // A role that runs keeps its start when something else is changed.
        if let existing, existing.starts_at <= Date() { return existing.starts_at }
        return Date()
    }
    private var end: Date? { length.end(from: max(start, Date()), custom: customEnd) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    cover
                    exerciseCard
                    periodCard
                    rightsCard
                    if existing != nil {
                        Button(tr("End the coach role", "Avslutt trenerrollen"), role: .destructive) { askingToEnd = true }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPremiumCanvas(accent: theme.emerald.opacity(0.14)).ignoresSafeArea())
            .navigationTitle(existing == nil ? tr("New coach", "Ny trener") : tr("Coach role", "Trenerrolle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .sheet(isPresented: $choosingExercise) {
                // The same choices as in a club match, so a coach can have any of them.
                ATHLTHCompetitionExercisePicker(allowed: [.strength], selected: [], templatesOnly: false) { item in
                    exerciseID = item.id
                    exerciseName = exerciseLibrary.entry(withID: item.id)
                        .map { exerciseLibrary.localizedExerciseName($0) } ?? item.name
                    choosingExercise = false
                }
            }
            .confirmationDialog(tr("End the coach role now?", "Avslutte trenerrollen nå?"),
                                isPresented: $askingToEnd, titleVisibility: .visible) {
                Button(tr("End the role", "Avslutt rollen"), role: .destructive) { Task { await endRole() } }
            } message: {
                Text(tr("\(name) stays in the club as before.", "\(name) er fortsatt med i klubben som før."))
            }
        }
        .tint(theme.emerald)
        .onAppear {
            guard !ready else { return }
            if let existing {
                exerciseID = existing.exercise_id
                exerciseName = ATHLTHClubExerciseName.text(existing.exercise_id, library: exerciseLibrary) ?? ""
                startsLater = existing.starts_at > Date()
                starts = max(existing.starts_at, Date())
                if let ends = existing.ends_at {
                    length = .custom
                    customEnd = max(ends, Date())
                }
            }
            ready = true
        }
    }

    private var cover: some View {
        HStack(spacing: 16) {
            Group {
                if let profile {
                    SocialAvatar(profile: profile, size: 64)
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(4)
            .overlay { Circle().strokeBorder(ATHLTHPersonCardStyle.champagne, lineWidth: 1.2) }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                ATHLTHClubKicker(text: tr("Coach", "Trener"), color: ATHLTHPersonCardStyle.champagne)
                Text(name)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(group.name)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.gradient, in: .rect(cornerRadius: 26))
        .accessibilityElement(children: .combine)
    }

    private var exerciseCard: some View {
        ATHLTHClubSectionCard(title: tr("What do they coach?", "Hva skal de trene?")) {
            VStack(spacing: 0) {
                choice(tr("The whole club", "Hele klubben"), tr("All exercises", "Alle øvelser"),
                       selected: exerciseID == nil) { exerciseID = nil }
                Divider()
                choice(exerciseID == nil ? tr("One exercise", "Én øvelse") : exerciseName,
                       exerciseID == nil ? tr("Choose which one", "Velg hvilken") : tr("Tap to choose another", "Trykk for å velge en annen"),
                       selected: exerciseID != nil) { choosingExercise = true }
            }
        }
    }

    private func choice(_ title: String, _ detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? theme.emerald : ATHLTHPlanDesign.ink.opacity(0.2))
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var periodCard: some View {
        ATHLTHClubSectionCard(title: tr("How long?", "Hvor lenge?")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(ATHLTHClubCoachLength.allCases) { value in
                    let selected = length == value
                    Button { length = value } label: {
                        Text(value.title)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selected ? theme.emerald : theme.emerald.opacity(0.07), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if length == .custom {
                DatePicker(tr("Last day", "Siste dag"), selection: $customEnd,
                           in: max(start, Date())..., displayedComponents: .date)
                    .font(.subheadline)
            }
            Divider()
            Toggle(tr("Starts later", "Starter senere"), isOn: $startsLater)
                .font(.subheadline)
            if startsLater {
                DatePicker(tr("From", "Fra"), selection: $starts, in: Date()...)
                    .font(.subheadline)
            }
            Label(periodText, systemImage: "calendar")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
    }

    private var periodText: String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.wide).year()) }
        let from = startsLater ? tr("From \(day(starts))", "Fra \(day(starts))") : tr("From now", "Fra nå")
        guard let end else { return from + tr(", until you end the role", ", til du avslutter rollen") }
        return from + tr(" through \(day(end)). Then the role ends by itself.",
                         " til og med \(day(end)). Da avsluttes rollen av seg selv.")
    }

    private var rightsCard: some View {
        ATHLTHClubSectionCard(title: tr("What a coach can do", "Dette kan en trener")) {
            VStack(alignment: .leading, spacing: 10) {
                right("checkmark", tr("Pick the team when the club meets another club", "Ta ut laget når klubben møter en annen klubb"))
                right("checkmark", tr("Compete on the team too", "Selv være med på laget"))
                right("checkmark", tr("Add content to the club", "Legge til innhold i klubben"))
                right("xmark", tr("Not change settings, members or roles", "Ikke endre innstillinger, medlemmer eller roller"))
            }
        }
    }

    private func right(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(symbol == "checkmark" ? theme.emerald : ATHLTHPlanDesign.secondaryInk)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
            }
            Button { Task { await save() } } label: {
                ATHLTHClubBottomLabel(title: existing == nil ? tr("Make coach", "Gjør til trener") : tr("Save", "Lagre"),
                                      symbol: "checkmark", theme: theme, busy: saving)
            }
            .buttonStyle(.plain)
        }
        .athlthClubBottomBar()
    }

    @MainActor private func save() async {
        guard !saving, groups.canManage(group) else { return }
        saving = true
        problem = nil
        defer { saving = false }
        do {
            try await ATHLTHClubCoachService.save(club: group.id, user: userID, exercise: exerciseID,
                                                  starts: start, ends: end, replaces: existing?.id)
            await onDone()
            dismiss()
        } catch {
            problem = "\(error)".contains("overlap")
                ? tr("\(name) already has this coach role in that period.", "\(name) har allerede denne trenerrollen i perioden.")
                : tr("The role was not saved. Check your connection and try again.",
                     "Rollen ble ikke lagret. Sjekk nettet og prøv igjen.")
        }
    }

    @MainActor private func endRole() async {
        guard !saving, let existing else { return }
        saving = true
        problem = nil
        defer { saving = false }
        do {
            try await ATHLTHClubCoachService.remove(existing.id)
            await onDone()
            dismiss()
        } catch {
            problem = tr("The role was not ended. Try again.", "Rollen ble ikke avsluttet. Prøv igjen.")
        }
    }
}

/// Picks one member: the club's coaches first, then everyone else.
struct ATHLTHClubCoachPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore

    let clubID: UUID
    let title: String
    let note: String
    let selected: UUID?
    /// Shown when the choice can be taken back.
    var clearTitle: String?
    /// When a coach role is given: owners and admins have it already.
    var leadersExcluded = false
    let onSelect: (UUID?) -> Void

    @State private var coaches: [ATHLTHClubCoach] = []
    @State private var query = ""

    private struct Person: Identifiable {
        let id: UUID
        let name: String
        let profile: SocialProfileCard?
        let role: String
        let isCoach: Bool
        /// Owners and admins can lead a match without being made coach.
        var canLead: Bool { isCoach || ATHLTHClubMemberRole.leadsMatches(role) }
    }

    private var people: [Person] {
        let active = Set(coaches.filter { !$0.hasEnded() }.map(\.user_id))
        return groups.members(in: clubID).map { member in
            let profile = groups.profileCard(for: member.userID)
            let name = profile?.resolvedName ?? tr("Club member", "Klubbmedlem")
            return Person(id: member.userID,
                          name: member.userID == session.profile.userID ? name + tr(" (you)", " (deg)") : name,
                          profile: profile, role: member.role, isCoach: active.contains(member.userID))
        }
        .filter { !(leadersExcluded && ATHLTHClubMemberRole.leadsMatches($0.role)) }
        .filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let everyone = people
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if groups.members(in: clubID).count > 8 {
                        ATHLTHLibrarySearchField(text: $query, englishPlaceholder: "Search member",
                                                 norwegianPlaceholder: "Søk etter medlem")
                    }
                    section(leadersExcluded ? tr("Coaches already", "Er trener fra før") : tr("Can lead the team", "Kan lede laget"),
                            everyone.filter(\.canLead))
                    section(tr("Other members", "Andre medlemmer"), everyone.filter { !$0.canLead })
                    if everyone.isEmpty && !query.isEmpty {
                        Text(tr("No matches.", "Ingen treff."))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    if let clearTitle, selected != nil {
                        Button(clearTitle) { onSelect(nil) }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
        }
        .tint(ATHLTHPlanDesign.accentInk)
        .task {
            if groups.membersByGroup[clubID] == nil { await groups.loadHubClubMembers(clubID) }
            if let rows = try? await ATHLTHClubCoachService.load(clubs: [clubID]) { coaches = rows }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ people: [Person]) -> some View {
        if !people.isEmpty {
            ATHLTHClubKicker(text: title).padding(.leading, 4).padding(.top, 4)
            VStack(spacing: 0) {
                ForEach(people) { person in
                    Button { onSelect(person.id) } label: { row(person) }.buttonStyle(.plain)
                    if person.id != people.last?.id { Divider().padding(.leading, 70) }
                }
            }
            .athlthPlanCard(radius: 22)
        }
    }

    private func row(_ person: Person) -> some View {
        HStack(spacing: 12) {
            if let profile = person.profile {
                SocialAvatar(profile: profile, size: 44)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.leading)
                if person.canLead {
                    Text(ATHLTHClubMemberRole.title(person.role, isCoach: person.isCoach))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Spacer(minLength: 6)
            if person.id == selected {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityAddTraits(person.id == selected ? .isSelected : [])
    }
}

/// The club's coaches, what they coach and for how long.
struct ATHLTHClubCaptainsView: View {
    private enum Sheet: Identifiable {
        case pick
        case edit(UUID, ATHLTHClubCoach?)
        var id: String {
            switch self {
            case .pick: "pick"
            case .edit(let user, let coach): "edit" + user.uuidString + (coach?.id.uuidString ?? "")
            }
        }
    }

    let group: CommunityGroupRecord
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @State private var coaches: [ATHLTHClubCoach] = []
    @State private var loaded = false
    @State private var failed = false
    @State private var sheet: Sheet?

    private var club: CommunityGroupRecord { groups.group(for: group.id) ?? group }

    var body: some View {
        let manages = groups.canManage(club)
        let current = coaches.filter { !$0.hasEnded() }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text(tr("A coach picks the team when the club meets another club, and can add content. The owner and admins can always do the same.",
                        "En trener tar ut laget når klubben møter en annen klubb, og kan legge til innhold. Eier og administratorer kan alltid gjøre det samme."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.bottom, 4)
                if failed {
                    Button(tr("Could not load the coaches. Try again", "Kunne ikke hente trenerne. Prøv igjen")) {
                        Task { await reload() }
                    }
                    .frame(minHeight: 44)
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                } else if current.isEmpty {
                    ContentUnavailableView(tr("No coaches yet", "Ingen trenere ennå"), systemImage: "clipboard")
                        .padding(.vertical, 20)
                }
                ForEach(current) { coach in card(coach, manages: manages) }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPremiumCanvas(accent: club.clubTheme.emerald.opacity(0.14)).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if manages {
                Button { sheet = .pick } label: {
                    ATHLTHClubBottomLabel(title: tr("Add coach", "Legg til trener"), symbol: "plus", theme: club.clubTheme)
                }
                .buttonStyle(.plain)
                .athlthClubBottomBar()
            }
        }
        .navigationTitle(tr("Coaches", "Trenere"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $sheet) { value in
            switch value {
            case .pick:
                ATHLTHClubCoachPicker(
                    clubID: group.id, title: tr("Add coach", "Legg til trener"),
                    note: tr("Choose a member. Then you choose what they coach and for how long.",
                             "Velg et medlem. Så velger du hva de skal trene og hvor lenge."),
                    selected: nil, leadersExcluded: true) { user in
                        if let user { sheet = .edit(user, nil) }
                    }
            case .edit(let user, let coach):
                ATHLTHClubCoachEditor(group: club, userID: user, existing: coach) { await reload() }
            }
        }
        .task(id: session.profile.userID) { await reload() }
        .refreshable { await reload() }
        .onChange(of: session.profile.userID) { _, _ in coaches = []; loaded = false; sheet = nil }
    }

    @ViewBuilder
    private func card(_ coach: ATHLTHClubCoach, manages: Bool) -> some View {
        if let profile = groups.profileCard(for: coach.user_id) {
            ATHLTHPersonCard(profile: profile, showsChevron: !manages) {
                detail(coach)
            } actions: {
                if manages { change(coach) }
            }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Club member", "Klubbmedlem"))
                        .font(.system(.body, design: .serif))
                        .foregroundStyle(ATHLTHPersonCardStyle.ivory)
                    detail(coach)
                }
                Spacer(minLength: 0)
                if manages { change(coach) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 88)
            .background(ATHLTHPersonCardStyle.night, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func detail(_ coach: ATHLTHClubCoach) -> some View {
        let what = ATHLTHClubExerciseName.text(coach.exercise_id, library: exerciseLibrary) ?? tr("The whole club", "Hele klubben")
        return Label(what + " · " + coach.period(), systemImage: "clipboard.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(ATHLTHPersonCardStyle.champagne)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
    }

    private func change(_ coach: ATHLTHClubCoach) -> some View {
        Button { sheet = .edit(coach.user_id, coach) } label: {
            Text(tr("Change", "Endre").uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(ATHLTHPersonCardStyle.champagne)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .overlay { Capsule().stroke(ATHLTHPersonCardStyle.champagne.opacity(0.4), lineWidth: 0.8) }
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @MainActor private func reload() async {
        let account = session.profile.userID
        await groups.loadHubClubMembers(group.id)
        do {
            let rows = try await ATHLTHClubCoachService.load(clubs: [group.id])
            guard !Task.isCancelled, session.profile.userID == account else { return }
            // The server gives them by start. Those who coach now come first.
            coaches = rows.filter { $0.isActive() } + rows.filter { !$0.isActive() }
            loaded = true
            failed = false
        } catch {
            guard !Task.isCancelled, session.profile.userID == account else { return }
            failed = coaches.isEmpty
        }
    }
}
