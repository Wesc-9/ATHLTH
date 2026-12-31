import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

enum ATHLTHClubSessionPolicy {
    /// At least an hour ahead, on a quarter. Nobody meets at 16:44.
    static func suggestedStart(now: Date) -> Date {
        let quarter: TimeInterval = 900
        return Date(timeIntervalSinceReferenceDate:
            ((now.timeIntervalSinceReferenceDate + 3_600) / quarter).rounded(.up) * quarter)
    }

    static func activityTitle(_ type: String) -> String {
        switch type {
        case "running": tr("Running", "Løping")
        case "walking": tr("Walking", "Gåing")
        case "cycling": tr("Cycling", "Sykling")
        case "strength": tr("Strength", "Styrke")
        default: type.capitalized
        }
    }

    static func activitySymbol(_ type: String) -> String {
        switch type {
        case "running": "figure.run"
        case "walking": "figure.walk"
        case "cycling": "figure.outdoor.cycle"
        case "strength": "dumbbell.fill"
        default: "figure.mixed.cardio"
        }
    }

    /// What was chosen under «Flere valg», or nil.
    static func moreSummary(_ options: CommunityGroupEventAdvancedOptions, cohosts: Int) -> String? {
        var parts: [String] = []
        if options.status == .draft { parts.append(tr("Draft", "Utkast")) }
        if options.repeatWeekly { parts.append(tr("Repeats weekly", "Gjentas ukentlig")) }
        if options.endsAt != nil { parts.append(tr("End time", "Sluttid")) }
        if options.rsvpDeadline != nil { parts.append(tr("Deadline", "Svarfrist")) }
        if cohosts > 0 { parts.append(cohosts == 1 ? tr("1 co-host", "1 medarrangør") : tr("\(cohosts) co-hosts", "\(cohosts) medarrangører")) }
        if options.organizerKind == .group { parts.append(tr("Hosted by the club", "Arrangert av klubben")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// What a club session is made of. The same whether it is new or changed.
struct ATHLTHClubSessionFields: View {
    let group: CommunityGroupRecord
    let earliestStart: Date
    @Binding var title: String
    @Binding var summary: String
    @Binding var startsAt: Date
    @Binding var meetingName: String
    @Binding var activity: CommunityGroupActivityDraft
    @Binding var options: CommunityGroupEventAdvancedOptions
    @Binding var cohostIDs: Set<UUID>

    private enum Page: String, Identifiable {
        case meetingPoint, activity, more
        var id: String { rawValue }
    }
    @State private var page: Page?

    private var theme: CommunityClubTheme { group.clubTheme }
    private var hasMeetingPoint: Bool {
        !meetingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || options.meetingLatitude != nil
    }

    var body: some View {
        VStack(spacing: 14) {
            nameCard
            timeCard
            activityCard
            participantsCard
        }
        .sheet(item: $page) { page in
            NavigationStack { content(page) }
        }
        .sensoryFeedback(.selection, trigger: activity.activityType)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 16)
            .athlthPlanCard(radius: 24)
    }

    private func note(_ text: String, isError: Bool = false) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(isError ? Color.red : ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 14)
    }

    private var nameCard: some View {
        card {
            ATHLTHClubTextRow(title: tr("Name", "Navn"), text: $title, prompt: tr("Name the session", "Gi økten et navn"))
                .accessibilityIdentifier("athlth-club-session-name")
            Divider()
            ATHLTHClubTextRow(title: tr("Description", "Beskrivelse"), text: $summary, axis: .vertical)
        }
    }

    private var timeCard: some View {
        card {
            DatePicker(selection: $startsAt, in: earliestStart..., displayedComponents: [.date, .hourAndMinute]) {
                Text(tr("Starts", "Starter"))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .datePickerStyle(.compact)
            .tint(theme.emerald)
            .frame(minHeight: 56)
            ATHLTHClubPopularDays(group: group, date: $startsAt)
                .padding(.bottom, 8)
            Divider()
            ATHLTHClubFormLinkRow(title: tr("Meeting point", "Møtested"),
                              value: hasMeetingPoint ? (meetingName.isEmpty ? tr("On the map", "På kartet") : meetingName)
                                  : tr("Choose on the map", "Velg på kartet"),
                              isPrompt: !hasMeetingPoint) { page = .meetingPoint }
            if hasMeetingPoint {
                Button(tr("Remove meeting point", "Fjern møtested"), role: .destructive) {
                    meetingName = ""
                    options.meetingLatitude = nil
                    options.meetingLongitude = nil
                }
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
            }
        }
    }

    private var activityCard: some View {
        card {
            ATHLTHClubMenuRow(title: tr("Activity", "Aktivitet"),
                              value: ATHLTHClubSessionPolicy.activityTitle(activity.activityType)) {
                Picker("", selection: Binding(
                    get: { activity.activityType },
                    set: { type in
                        guard type != activity.activityType else { return }
                        activity.activityType = type
                        activity.normalizeForActivityChange()
                    })) {
                    ForEach(["running", "walking", "cycling", "strength"], id: \.self) { type in
                        Label(ATHLTHClubSessionPolicy.activityTitle(type),
                              systemImage: ATHLTHClubSessionPolicy.activitySymbol(type)).tag(type)
                    }
                }
            }
            Divider()
            ATHLTHClubFormLinkRow(title: tr("Content", "Innhold"), value: activity.configuration.compactSummary) { page = .activity }
            if let problem = activity.validationMessage { note(problem, isError: true) }
        }
    }

    private var participantsCard: some View {
        card {
            Toggle(isOn: Binding(
                get: { options.capacity != nil },
                set: { options.capacity = $0 ? options.capacity ?? 20 : nil })) {
                Text(tr("Limit participants", "Begrens deltakere"))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .tint(theme.emerald)
            .frame(minHeight: 52)
            if let capacity = options.capacity {
                Divider()
                Stepper(value: Binding(get: { capacity }, set: { options.capacity = $0 }), in: 1...5_000) {
                    HStack {
                        Text(tr("Places", "Plasser"))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Spacer()
                        Text("\(capacity)")
                            .fontWeight(.medium)
                            .monospacedDigit()
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    .font(.subheadline)
                }
                .frame(minHeight: 52)
                note(tr("When the session is full, new people join a waiting list.",
                        "Når økten er full, havner nye på venteliste."))
            }
            Divider()
            ATHLTHClubFormLinkRow(
                title: tr("More choices", "Flere valg"),
                value: ATHLTHClubSessionPolicy.moreSummary(options, cohosts: cohostIDs.count)
                    ?? tr("Co-hosts, repeat, deadline", "Medarrangører, gjentakelse, frist"),
                isPrompt: ATHLTHClubSessionPolicy.moreSummary(options, cohosts: cohostIDs.count) == nil) { page = .more }
            note(tr("Only members of \(group.name) can see the session.", "Bare medlemmer av \(group.name) kan se økten."))
        }
    }

    @ViewBuilder
    private func content(_ page: Page) -> some View {
        switch page {
        case .meetingPoint:
            CommunityEventMapPlacePickerView(
                initialName: meetingName, initialLatitude: options.meetingLatitude, initialLongitude: options.meetingLongitude
            ) { place in
                meetingName = place.displayName
                options.meetingLatitude = place.latitude
                options.meetingLongitude = place.longitude
                self.page = nil
            }
        case .activity:
            Form { CommunityGroupActivityEditor(draft: $activity) }
                .navigationTitle(tr("Content", "Innhold"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { doneButton }
        case .more:
            Form {
                CommunityGroupEventAdvancedEditor(
                    group: group, eventStartsAt: startsAt, options: $options, cohostIDs: $cohostIDs,
                    routeStart: activity.configuration.route?.coordinates.first)
            }
            .navigationTitle(tr("More choices", "Flere valg"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { doneButton }
        }
    }

    private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button(tr("Done", "Ferdig")) { page = nil }
        }
    }
}

/// The activity on the club's colour, over the picture like the club's own.
private struct ATHLTHClubSessionBadge: View {
    let theme: CommunityClubTheme
    let clubName: String
    let title: String
    let activityType: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Image(systemName: ATHLTHClubSessionPolicy.activitySymbol(activityType))
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(theme.gradient)
                .clipShape(.rect(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white, lineWidth: 3) }
                .padding(.top, -34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                Text(clubName)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
            }
            .padding(.top, 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The page around the fields, like the club settings.
private struct ATHLTHClubSessionPage<Content: View>: View {
    let theme: CommunityClubTheme
    let title: String
    let actionTitle: String
    let canSave: Bool
    let isSaving: Bool
    @Binding var failure: String?
    let onSave: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) { content }
                    .disabled(isSaving)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPremiumCanvas(accent: theme.emerald.opacity(0.14)))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ATHLTHClubFormButton(title: actionTitle, theme: theme, isEnabled: canSave, action: onSave)
                        .accessibilityIdentifier("athlth-club-session-save")
                }
            }
            .alert(tr("Could not save the session", "Kunne ikke lagre økten"),
                   isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
        }
        .interactiveDismissDisabled(isSaving)
    }
}

// MARK: - New

struct CommunityGroupEventCreateView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore

    let group: CommunityGroupRecord

    @State private var title = ""
    @State private var summary = ""
    @State private var startsAt: Date
    @State private var meetingName = ""
    @State private var activity = CommunityGroupActivityDraft()
    @State private var options = CommunityGroupEventAdvancedOptions()
    @State private var cohostIDs: Set<UUID> = []
    @State private var imageData: Data?
    @State private var artwork: ATHLTHStandardArtwork?
    @State private var saving = false
    @State private var failure: String?

    /// The picture of the session that is copied.
    private let copiedImage: String?
    @State private var keepsCopiedImage = true

    init(group: CommunityGroupRecord, initialStart: Date? = nil) {
        self.group = group
        copiedImage = nil
        _startsAt = State(initialValue: initialStart ?? ATHLTHClubSessionPolicy.suggestedStart(now: Date()))
    }

    /// Everything filled in, a week later or on the first coming week.
    init(group: CommunityGroupRecord, copying event: CommunityGroupEventRecord) {
        self.group = group
        var start = ATHLTHClubSessionCopy.moved(event.startsAt, days: 7)
        while start <= Date() { start = ATHLTHClubSessionCopy.moved(start, days: 7) }
        let picture = ATHLTHStandardArtwork(reference: event.imageURL)
        copiedImage = picture == nil ? event.imageURL : nil
        _artwork = State(initialValue: picture)
        _title = State(initialValue: event.title)
        _summary = State(initialValue: event.summary)
        _meetingName = State(initialValue: event.meetingName)
        _activity = State(initialValue: CommunityGroupActivityDraft.existing(event.activityConfiguration))
        _options = State(initialValue: ATHLTHClubSessionCopy.options(event, start: start))
        _startsAt = State(initialValue: start)
    }

    private var currentGroup: CommunityGroupRecord { groups.group(for: group.id) ?? group }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canCreate: Bool { !cleanTitle.isEmpty && activity.validationMessage == nil && !saving }

    var body: some View {
        let club = currentGroup
        ATHLTHClubSessionPage(
            theme: club.clubTheme, title: tr("New group session", "Ny fellesøkt"),
            actionTitle: saving ? tr("Creating…", "Oppretter…") : tr("Create", "Opprett"),
            canSave: canCreate, isSaving: saving, failure: $failure, onSave: create
        ) {
            ATHLTHClubCoverCard(theme: club.clubTheme, imageData: $imageData, artwork: $artwork,
                                savedReference: keepsCopiedImage ? copiedImage : nil,
                                onRemoveSaved: copiedImage == nil ? nil : { keepsCopiedImage = false }) {
                ATHLTHClubSessionBadge(theme: club.clubTheme, clubName: club.name,
                                       title: cleanTitle.isEmpty ? tr("New group session", "Ny fellesøkt") : cleanTitle,
                                       activityType: activity.activityType)
            }
            ATHLTHClubSessionFields(
                group: club, earliestStart: Date(), title: $title, summary: $summary, startsAt: $startsAt,
                meetingName: $meetingName, activity: $activity, options: $options, cohostIDs: $cohostIDs)
        }
    }

    private func create() {
        guard canCreate else { return }
        guard startsAt > Date().addingTimeInterval(-30) else {
            failure = tr("Choose a future start time.", "Velg et starttidspunkt frem i tid.")
            return
        }
        let configuration = activity.configuration
        Task {
            saving = true
            let created = await groups.createEvent(
                groupID: currentGroup.id, title: title, summary: summary,
                activityType: configuration.activityType, startsAt: startsAt, meetingName: meetingName,
                imageData: imageData, imageReference: artwork?.reference ?? (keepsCopiedImage ? copiedImage : nil),
                activityConfiguration: configuration, advancedOptions: options, cohostIDs: Array(cohostIDs))
            saving = false
            if created {
                dismiss()
            } else {
                failure = groups.errorMessage ?? tr("ATHLTH could not create the session.", "ATHLTH klarte ikke å opprette økten.")
            }
        }
    }
}

// MARK: - Change

struct CommunityGroupEventEditView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var advanced = CommunityGroupAdvancedStore()

    let group: CommunityGroupRecord
    let event: CommunityGroupEventRecord
    let onSaved: () -> Void

    @State private var title: String
    @State private var summary: String
    @State private var startsAt: Date
    @State private var meetingName: String
    @State private var activity: CommunityGroupActivityDraft
    @State private var options: CommunityGroupEventAdvancedOptions
    @State private var cohostIDs: Set<UUID>
    @State private var saving = false
    @State private var failure: String?

    init(group: CommunityGroupRecord, event: CommunityGroupEventRecord, existingHostIDs: Set<UUID>,
         onSaved: @escaping () -> Void) {
        self.group = group
        self.event = event
        self.onSaved = onSaved
        _title = State(initialValue: event.title)
        _summary = State(initialValue: event.summary)
        _startsAt = State(initialValue: event.startsAt)
        _meetingName = State(initialValue: event.meetingName)
        _activity = State(initialValue: CommunityGroupActivityDraft.existing(event.activityConfiguration))
        _cohostIDs = State(initialValue: existingHostIDs)

        var saved = CommunityGroupEventAdvancedOptions()
        saved.organizerKind = event.organizerKind
        saved.status = CommunityGroupContentStatus(rawValue: event.status) ?? .upcoming
        saved.capacity = event.capacity
        saved.rsvpDeadline = event.rsvpDeadline
        saved.endsAt = event.endsAt
        saved.meetingLatitude = event.meetingLatitude
        saved.meetingLongitude = event.meetingLongitude
        saved.repeatWeekly = event.repeatRule == "weekly"
        saved.repeatUntil = event.repeatUntil
        _options = State(initialValue: saved)
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !cleanTitle.isEmpty && activity.validationMessage == nil && !saving }

    var body: some View {
        ATHLTHClubSessionPage(
            theme: group.clubTheme, title: tr("Change session", "Endre fellesøkt"),
            actionTitle: saving ? tr("Saving…", "Lagrer…") : tr("Save", "Lagre"),
            canSave: canSave, isSaving: saving, failure: $failure, onSave: save
        ) {
            ATHLTHClubCoverCard(theme: group.clubTheme, imageData: .constant(nil),
                                artwork: .constant(ATHLTHStandardArtwork(reference: event.imageURL)),
                                savedReference: event.imageURL, allowsChange: false) {
                ATHLTHClubSessionBadge(theme: group.clubTheme, clubName: group.name,
                                       title: cleanTitle.isEmpty ? event.title : cleanTitle,
                                       activityType: activity.activityType)
            }
            ATHLTHClubSessionFields(
                group: group, earliestStart: min(event.startsAt, Date()), title: $title, summary: $summary,
                startsAt: $startsAt, meetingName: $meetingName, activity: $activity, options: $options, cohostIDs: $cohostIDs)
            Label(tr("People who are going, or may be, are told when the time, place or activity changes.",
                     "De som kommer, eller kanskje kommer, får beskjed når tid, sted eller aktivitet endres."),
                  systemImage: "bell.badge")
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private func save() {
        guard canSave else { return }
        if let deadline = options.rsvpDeadline, deadline > startsAt {
            failure = tr("The deadline must be before the session starts.", "Svarfristen må være før økten starter.")
            return
        }
        if let end = options.endsAt, end <= startsAt {
            failure = tr("The end must be after the start.", "Slutten må være etter starten.")
            return
        }
        let configuration = activity.configuration
        Task {
            saving = true
            var saved = await advanced.updateEvent(
                eventID: event.id, title: title, summary: summary, activityType: configuration.activityType,
                startsAt: startsAt, meetingName: meetingName, activityConfiguration: configuration, options: options)
            if saved {
                saved = await advanced.setHosts(groupID: group.id, contentType: "event", contentID: event.id,
                                                userIDs: Array(cohostIDs))
            }
            saving = false
            if saved {
                onSaved()
                dismiss()
            } else {
                failure = advanced.errorMessage ?? tr("ATHLTH could not save the session.", "ATHLTH klarte ikke å lagre økten.")
            }
        }
    }
}
