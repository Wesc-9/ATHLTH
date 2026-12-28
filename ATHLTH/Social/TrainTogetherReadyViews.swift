import SwiftUI

/// "Invite": athletes who have said they are ready. No position is shown,
/// only the area they typed themselves.
struct TrainTogetherReadyList: View {
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    let audience: TrainTogetherAudienceFilter
    let searchText: String
    let onBecomeReady: () -> Void
    let onCreate: (TrainTogetherInvitee) -> Void

    @State private var expandedID: UUID?
    @State private var editingHabit = false

    var body: some View {
        let people = filtered
        VStack(alignment: .leading, spacing: 12) {
            if !hub.partners.isEmpty && searchText.isEmpty {
                TrainTogetherPartnersStrip(partners: hub.partners, onCreate: onCreate)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(english: "READY NOW", norwegian: "KLARE NÅ"))
                    .font(.caption.weight(.bold))
                    .kerning(0.8)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(ATHLTHLocalization.choose(english: "Friends first", norwegian: "Venner først"))
                    .font(.caption)
            }
            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)

            if people.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.clock")
                        .font(.title2)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .accessibilityHidden(true)
                    Text(ATHLTHLocalization.choose(english: "Nobody is ready right now",
                                                   norwegian: "Ingen er klare akkurat nå"))
                        .font(.headline)
                    Text(ATHLTHLocalization.choose(
                        english: "Say you're ready, so others can invite you.",
                        norwegian: "Meld deg klar, så kan andre invitere deg."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .multilineTextAlignment(.center)
                    TrainTogetherPillButton(
                        title: ATHLTHLocalization.choose(english: "I'm ready", norwegian: "Meld meg klar"),
                        action: onBecomeReady
                    )
                }
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .athlthTrainTogetherCard(radius: 22, subtle: true)
            } else {
                ForEach(people) { athlete in
                    TrainTogetherReadyRow(
                        athlete: athlete,
                        expanded: expandedID == athlete.id,
                        onToggle: { toggle(athlete.id) },
                        onCreate: onCreate
                    )
                }
            }

            Text(ATHLTHLocalization.choose(
                english: "No position is shown. “Ready” disappears by itself.",
                norwegian: "Ingen posisjon vises. «Klar» forsvinner av seg selv."))
                .font(.caption)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.top, 4)

            TrainTogetherHabitsSection(
                habits: filteredHabits,
                mine: hub.myHabit,
                onEdit: { editingHabit = true },
                onCreate: onCreate
            )
            .padding(.top, 8)
        }
        .sheet(isPresented: $editingHabit) {
            TrainTogetherHabitSheet()
                .environmentObject(hub)
        }
    }

    private var filteredHabits: [TrainTogetherHabit] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return hub.habits.filter { habit in
            audience.includes(TrainTogetherRelation(serverValue: habit.relation)) &&
                (query.isEmpty ||
                 habit.displayName.localizedCaseInsensitiveContains(query) ||
                 habit.area.localizedCaseInsensitiveContains(query))
        }
    }

    private var filtered: [TrainTogetherReadyAthlete] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return hub.readyAthletes
            .filter { athlete in
                audience.includes(athlete.resolvedRelation) &&
                    (query.isEmpty ||
                     athlete.displayName.localizedCaseInsensitiveContains(query) ||
                     athlete.area.localizedCaseInsensitiveContains(query))
            }
            .sorted { rank($0) == rank($1) ? $0.startsAt < $1.startsAt : rank($0) < rank($1) }
    }

    private func rank(_ athlete: TrainTogetherReadyAthlete) -> Int {
        switch athlete.resolvedRelation {
        case .friend: return 0
        case .club, .me: return 1
        case .everyone: return 2
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(.snappy) {
            expandedID = expandedID == id ? nil : id
        }
    }
}

struct TrainTogetherReadyRow: View {
    let athlete: TrainTogetherReadyAthlete
    let expanded: Bool
    let onToggle: () -> Void
    let onCreate: (TrainTogetherInvitee) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SocialAvatar(profile: athlete.card, size: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(athlete.displayName)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        TrainTogetherRelationTag(relation: athlete.resolvedRelation)
                    }
                    Text(TrainTogetherReadyText.wants(sports: athlete.sports, start: athlete.startsAt, end: athlete.endsAt))
                        .font(.subheadline)
                    Text(why)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                TrainTogetherPillButton(
                    title: expanded
                        ? ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")
                        : ATHLTHLocalization.choose(english: "Invite", norwegian: "Inviter"),
                    prominent: !expanded,
                    action: onToggle
                )
            }
            if let note = athlete.note, !note.isEmpty {
                Text("«\(note)»")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if expanded {
                TrainTogetherInvitePanel(athlete: athlete, onCreate: onCreate)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(14)
        .athlthTrainTogetherCard(radius: 18, subtle: true)
    }

    private var why: String {
        var parts: [String] = []
        if athlete.resolvedRelation != .friend, athlete.mutualCount > 0 {
            parts.append(athlete.mutualCount == 1
                         ? ATHLTHLocalization.choose(english: "1 mutual friend", norwegian: "1 felles venn")
                         : ATHLTHLocalization.format(english: "%d mutual friends", norwegian: "%d felles venner",
                                                     athlete.mutualCount))
        }
        parts.append(athlete.area)
        return parts.joined(separator: " · ")
    }
}

enum TrainTogetherReadyText {
    static func wants(sports: [String], start: Date, end: Date, now: Date = Date(),
                      calendar: Calendar = .current) -> String {
        let activity: String
        if sports.count >= 4 {
            activity = ATHLTHLocalization.choose(english: "Anything", norwegian: "Alt")
        } else {
            activity = sports.map { TrainTogetherSport.title(rawValue: $0) }.joined(separator: ", ")
        }
        return "\(activity) · \(window(start: start, end: end, now: now, calendar: calendar))"
    }

    static func window(start: Date, end: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if !calendar.isDate(start, inSameDayAs: end) {
            let last = end.formatted(.dateTime.weekday(.wide))
            return ATHLTHLocalization.format(english: "until %@", norwegian: "til %@", last)
        }
        let day = TrainTogetherDayLabel.title(for: start, now: now, calendar: calendar).localizedLowercase
        let to = end.formatted(date: .omitted, time: .shortened)
        if start <= now {
            return ATHLTHLocalization.format(english: "%@ until %@", norwegian: "%@ til %@", day, to)
        }
        let from = start.formatted(date: .omitted, time: .shortened)
        return "\(day) \(from)–\(to)"
    }
}

/// "What are you inviting to?" Sends an invitation to one of your own
/// workouts, starts a new one, or (friends only) just asks in a message.
struct TrainTogetherInvitePanel: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    let athlete: TrainTogetherReadyAthlete
    let onCreate: (TrainTogetherInvitee) -> Void

    private enum Choice: Hashable {
        case workout(UUID)
        case newWorkout
        case ask
    }

    @State private var choice: Choice = .newWorkout
    @State private var isSending = false
    @State private var didAsk = false
    @State private var confirmBlock = false
    @State private var showingReport = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text(ATHLTHLocalization.choose(english: "What are you inviting to?",
                                           norwegian: "Hva inviterer du til?"))
                .font(.subheadline.weight(.semibold))
            ForEach(ownWorkouts) { post in
                option(.workout(post.id), title: title(for: post),
                       done: hub.hasSentInvite(postID: post.id, recipient: athlete.userID))
            }
            option(.newWorkout, title: ATHLTHLocalization.choose(english: "A new workout", norwegian: "En ny økt"))
            if athlete.resolvedRelation == .friend {
                option(.ask, title: ATHLTHLocalization.choose(
                    english: "Just ask: train together today?",
                    norwegian: "Bare spør: trene sammen i dag?"), done: didAsk)
            }
            Button(action: send) {
                Text(sendTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(ATHLTHTrainTogetherDesign.accent, in: .rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(isSending || alreadySent)
            .opacity(alreadySent ? 0.55 : 1)

            if athlete.resolvedRelation != .friend {
                HStack(spacing: 14) {
                    NavigationLink {
                        FriendProfileView(userID: athlete.userID)
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Profile", norwegian: "Se profil"))
                    }
                    if !social.isFollowing(athlete.userID) {
                        Button(ATHLTHLocalization.choose(english: "Follow", norwegian: "Følg"), action: follow)
                    }
                    Spacer()
                    Menu(ATHLTHLocalization.choose(english: "Block or report", norwegian: "Blokker eller rapporter"),
                         systemImage: "ellipsis.circle") {
                        Button(ATHLTHLocalization.choose(english: "Report", norwegian: "Rapporter"),
                               systemImage: "exclamationmark.bubble") { showingReport = true }
                        Button(ATHLTHLocalization.choose(english: "Block", norwegian: "Blokker"),
                               systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .confirmationDialog(
                        ATHLTHLocalization.choose(english: "Block this athlete?", norwegian: "Blokkere denne personen?"),
                        isPresented: $confirmBlock, titleVisibility: .visible
                    ) {
                        Button(ATHLTHLocalization.choose(english: "Block", norwegian: "Blokker"),
                               role: .destructive, action: block)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .tint(ATHLTHTrainTogetherDesign.accent)
                .frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $showingReport) {
            TrainTogetherReportSheet(userID: athlete.userID)
        }
    }

    private var ownWorkouts: [TrainTogetherPost] {
        let me = session.profile.userID
        return Array(marketplace.posts
            .filter { $0.creatorID == me && $0.status == .open && $0.scheduledStart > Date() && $0.spotsLeft > 0 }
            .sorted { $0.scheduledStart < $1.scheduledStart }
            .prefix(3))
    }

    private var alreadySent: Bool {
        switch choice {
        case .workout(let id): return hub.hasSentInvite(postID: id, recipient: athlete.userID)
        case .ask: return didAsk
        case .newWorkout: return false
        }
    }

    private var sendTitle: String {
        if alreadySent { return ATHLTHLocalization.choose(english: "Sent ✓", norwegian: "Sendt ✓") }
        switch choice {
        case .newWorkout: return ATHLTHLocalization.choose(english: "Set up the workout", norwegian: "Sett opp økten")
        case .workout: return ATHLTHLocalization.choose(english: "Send invitation", norwegian: "Send invitasjon")
        case .ask: return ATHLTHLocalization.choose(english: "Send question", norwegian: "Send spørsmålet")
        }
    }

    private func title(for post: TrainTogetherPost) -> String {
        "\(post.title) · \(TrainTogetherDayLabel.title(for: post.scheduledStart).localizedLowercase) \(post.scheduledStart.formatted(date: .omitted, time: .shortened))"
    }

    private func option(_ value: Choice, title: String, done: Bool = false) -> some View {
        Button {
            choice = value
        } label: {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Image(systemName: done ? "paperplane.circle.fill"
                      : choice == value ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(choice == value ? ATHLTHTrainTogetherDesign.accentSoft : ATHLTHTrainTogetherDesign.surface,
                        in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(choice == value ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.outline,
                                  lineWidth: choice == value ? 1.5 : 0.8)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice == value ? [.isSelected] : [])
    }

    private func send() {
        switch choice {
        case .newWorkout:
            onCreate(TrainTogetherInvitee(id: athlete.userID, name: athlete.displayName))
        case .workout(let postID):
            Task {
                isSending = true
                _ = await hub.sendInvite(postID: postID, recipientID: athlete.userID, message: nil)
                isSending = false
            }
        case .ask:
            ask()
        }
    }

    private func ask() {
        Task {
            isSending = true
            defer { isSending = false }
            do {
                let conversationID = try await messaging.openConversation(with: athlete.userID)
                didAsk = await messaging.send(
                    to: athlete.userID,
                    conversationID: conversationID,
                    body: ATHLTHLocalization.choose(english: "Want to train together today?",
                                                    norwegian: "Vil du trene sammen i dag?")
                )
                if !didAsk { hub.errorMessage = messaging.errorMessage }
            } catch {
                if !TrainTogetherMarketplaceErrorPolicy.isCancellation(error) {
                    hub.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func follow() {
        Task {
            // The real profile decides between following and asking to follow.
            guard let profile = await social.profileCard(athlete.userID) else { return }
            await social.follow(profile)
        }
    }

    private func block() {
        Task {
            guard await social.block(athlete.userID) else { return }
            await hub.refresh()
        }
    }
}

/// "I'm ready": others may invite you until the window ends.
struct TrainTogetherReadySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    private enum Activity: Hashable, CaseIterable {
        case running, strength, walking, all

        var sports: [String] {
            switch self {
            case .running: return [WorkoutKind.running.rawValue]
            case .strength: return [WorkoutKind.strength.rawValue]
            case .walking: return [WorkoutKind.walking.rawValue]
            case .all:
                return [WorkoutKind.running.rawValue, WorkoutKind.strength.rawValue,
                        WorkoutKind.walking.rawValue, WorkoutKind.custom.rawValue]
            }
        }

        var title: String {
            switch self {
            case .running: return TrainTogetherSport.title(.running)
            case .strength: return TrainTogetherSport.title(.strength)
            case .walking: return TrainTogetherSport.title(.walking)
            case .all: return ATHLTHLocalization.choose(english: "Anything", norwegian: "Alt")
            }
        }
    }

    @State private var activity: Activity = .all
    @State private var day: TrainTogetherReadyDay = .today
    @State private var part: TrainTogetherReadyPart = .evening
    @State private var note = ""
    @State private var area = ""
    @State private var visibility: TrainTogetherVisibility = .friends
    @State private var askingAdult = false
    @State private var didPrefill = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHLocalization.choose(english: "I'm ready", norwegian: "Jeg er klar"))
                            .font(.system(.title, design: .serif, weight: .bold))
                        Text(ATHLTHLocalization.choose(english: "Others can invite you to a workout.",
                                                       norwegian: "Andre kan invitere deg til en økt."))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    }

                    section(ATHLTHLocalization.choose(english: "Activity", norwegian: "Til hva")) {
                        chips(Activity.allCases, selection: $activity) { $0.title }
                    }

                    section(ATHLTHLocalization.choose(english: "When", norwegian: "Når")) {
                        chips(TrainTogetherReadyDay.allCases, selection: $day) { $0.title }
                        if day != .week {
                            chips(availableParts, selection: $part) { $0.title }
                        }
                    }

                    section(ATHLTHLocalization.choose(english: "Short message (optional)",
                                                      norwegian: "Kort melding (valgfritt)")) {
                        field(ATHLTHLocalization.choose(english: "Easy pace, happy to chat",
                                                        norwegian: "Rolig tempo, gjerne en prat"),
                              text: $note)
                    }

                    section(ATHLTHLocalization.choose(english: "Area (instead of position)",
                                                      norwegian: "Område (i stedet for posisjon)")) {
                        field(ATHLTHLocalization.choose(english: "For example the city centre",
                                                        norwegian: "For eksempel Sentrum"),
                              text: $area)
                    }

                    section(ATHLTHLocalization.choose(english: "Who can see it", norwegian: "Hvem kan se det")) {
                        chips(audiences, selection: visibilityBinding) { $0.title }
                        Text(explanation)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: save) {
                        Text(hub.myReady == nil
                             ? ATHLTHLocalization.choose(english: "I'm ready", norwegian: "Meld meg klar")
                             : ATHLTHLocalization.choose(english: "Update", norwegian: "Oppdater"))
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(ATHLTHTrainTogetherDesign.accent, in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)

                    if hub.myReady != nil {
                        Button(ATHLTHLocalization.choose(english: "Take me off the list", norwegian: "Ta meg av lista"),
                               role: .destructive, action: remove)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .padding(18)
            }
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
            }
            .alert(
                ATHLTHLocalization.choose(english: "Visible to everyone", norwegian: "Synlig for alle"),
                isPresented: $askingAdult
            ) {
                Button(ATHLTHLocalization.choose(english: "I am 18 or older", norwegian: "Jeg er 18 år eller eldre"),
                       action: confirmAdult)
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Showing yourself to people you don't know is only for adults.",
                    norwegian: "Å vise seg for folk du ikke kjenner er bare for voksne."))
            }
            .alert(
                ATHLTHLocalization.choose(english: "Could not save", norwegian: "Kunne ikke lagre"),
                isPresented: errorBinding
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(hub.errorMessage ?? "")
            }
            .onAppear(perform: prefill)
            .onChange(of: day) { keepPartAvailable() }
        }
    }

    private var audiences: [TrainTogetherVisibility] {
        TrainTogetherVisibility.allCases.filter { $0 != .extended && ($0 != .club || !hub.clubs.isEmpty) }
    }

    private var availableParts: [TrainTogetherReadyPart] {
        TrainTogetherReadyPart.allCases.filter { $0.window(day: day) != nil }
    }

    private var visibilityBinding: Binding<TrainTogetherVisibility> {
        Binding(
            get: { visibility },
            set: { value in
                if value == .everyone && !hub.adultConfirmed {
                    askingAdult = true
                } else {
                    visibility = value
                }
            }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { hub.errorMessage != nil }, set: { if !$0 { hub.errorMessage = nil } })
    }

    private var selectedWindow: (start: Date, end: Date)? {
        if day == .week { return day.weekWindow() }
        return part.window(day: day)
    }

    private var canSave: Bool {
        let cleanArea = area.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleanArea.count >= 2 && selectedWindow != nil && !hub.isWorking
    }

    private var explanation: String {
        let until = selectedWindow.map {
            "\(TrainTogetherDayLabel.title(for: $0.end).localizedLowercase) \($0.end.formatted(date: .omitted, time: .shortened))"
        } ?? ""
        let base = ATHLTHLocalization.format(
            english: "You leave the list %@, or once you have a workout.",
            norwegian: "Du tas av lista %@, eller når du har fått en økt.", until)
        guard visibility == .everyone else { return base }
        return base + " " + ATHLTHLocalization.choose(
            english: "Everyone then sees your name, area and what you're ready for. Strangers can only send you a workout, not free text.",
            norwegian: "Da ser alle navnet, området og hva du er klar for. Ukjente kan bare sende deg en økt, ikke fri tekst.")
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func chips<Value: Hashable>(_ values: [Value], selection: Binding<Value>,
                                        title: @escaping (Value) -> String) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(values, id: \.self) { value in
                    TrainTogetherChip(title: title(value), selected: selection.wrappedValue == value) {
                        selection.wrappedValue = value
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func field(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text, axis: .vertical)
            .lineLimit(1...3)
            .padding(14)
            .background(ATHLTHTrainTogetherDesign.surface, in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(ATHLTHTrainTogetherDesign.outline, lineWidth: 0.8)
            }
    }

    private func prefill() {
        guard !didPrefill else { return }
        didPrefill = true
        if let current = hub.myReady {
            activity = Activity.allCases.first { $0.sports.first == current.sports.first && $0.sports.count == current.sports.count } ?? .all
            area = current.area
            note = current.note ?? ""
            visibility = TrainTogetherVisibility(rawValue: current.audience) ?? .friends
        }
        if part.window(day: day) == nil { day = .tomorrow }
    }

    private func keepPartAvailable() {
        guard day != .week, part.window(day: day) == nil, let first = availableParts.first else { return }
        part = first
    }

    private func confirmAdult() {
        visibility = .everyone
        Task { await hub.confirmAdult() }
    }

    private func save() {
        guard let window = selectedWindow else { return }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArea = area.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = TrainTogetherReadyStatus(
            userID: session.profile.userID,
            sports: activity.sports,
            startsAt: window.start,
            endsAt: window.end,
            area: String(cleanArea.prefix(80)),
            note: cleanNote.isEmpty ? nil : String(cleanNote.prefix(140)),
            audience: visibility.rawValue,
            adultConfirmed: visibility == .everyone
        )
        Task {
            if await hub.saveReady(status) { dismiss() }
        }
    }

    private func remove() {
        Task {
            if await hub.clearReady() { dismiss() }
        }
    }
}

enum TrainTogetherReadyDay: Hashable, CaseIterable {
    case today, tomorrow, week

    var title: String {
        switch self {
        case .today: return ATHLTHLocalization.choose(english: "Today", norwegian: "I dag")
        case .tomorrow: return ATHLTHLocalization.choose(english: "Tomorrow", norwegian: "I morgen")
        case .week: return ATHLTHLocalization.choose(english: "This week", norwegian: "Denne uka")
        }
    }

    /// From now until the end of the sixth day ahead.
    func weekWindow(now: Date = Date(), calendar: Calendar = .current) -> (start: Date, end: Date)? {
        guard let last = calendar.date(byAdding: .day, value: 6, to: now),
              let end = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: last) else { return nil }
        return (now, end)
    }
}

enum TrainTogetherReadyPart: Hashable, CaseIterable {
    case morning, day, evening

    var title: String {
        switch self {
        case .morning: return ATHLTHLocalization.choose(english: "Morning", norwegian: "Morgen")
        case .day: return ATHLTHLocalization.choose(english: "Daytime", norwegian: "Dag")
        case .evening: return ATHLTHLocalization.choose(english: "Evening", norwegian: "Kveld")
        }
    }

    private var hours: (from: Int, to: Int, minute: Int) {
        switch self {
        case .morning: return (6, 11, 0)
        case .day: return (11, 17, 0)
        case .evening: return (17, 23, 59)
        }
    }

    /// Nil when this part of the day is already over.
    func window(day: TrainTogetherReadyDay, now: Date = Date(),
                calendar: Calendar = .current) -> (start: Date, end: Date)? {
        guard day != .week,
              let date = calendar.date(byAdding: .day, value: day == .today ? 0 : 1, to: now),
              let from = calendar.date(bySettingHour: hours.from, minute: 0, second: 0, of: date),
              let to = calendar.date(bySettingHour: hours.to, minute: hours.minute, second: 0, of: date),
              to > now else { return nil }
        return (max(from, now), to)
    }
}
