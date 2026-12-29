import SwiftUI
import UIKit
import UserNotifications

/// What a member wants to hear about from one club.
struct ATHLTHClubNotificationChoices: Hashable {
    enum Topic: String, CaseIterable, Identifiable {
        case replies, posts, chat, events, challenges, matches, requests

        var id: String { rawValue }
        /// Topics every member can choose. Requests are for those who run the club.
        static let member: [Topic] = [.replies, .posts, .chat, .events, .challenges, .matches]
        /// Loud topics that are left out of «Det viktigste».
        static let chatty: Set<Topic> = [.posts, .chat]

        var symbol: String {
            switch self {
            case .replies: "arrowshape.turn.up.left"
            case .posts: "text.bubble"
            case .chat: "bubble.left.and.bubble.right"
            case .events: "calendar"
            case .challenges: "trophy"
            case .matches: "shield.lefthalf.filled"
            case .requests: "person.badge.clock"
            }
        }

        var title: String {
            switch self {
            case .replies: ATHLTHLocalization.choose(english: "Replies to you", norwegian: "Svar til deg")
            case .posts: ATHLTHLocalization.choose(english: "Posts", norwegian: "Innlegg")
            case .chat: ATHLTHLocalization.choose(english: "Chat", norwegian: "Chat")
            case .events: ATHLTHLocalization.choose(english: "New sessions", norwegian: "Nye fellesøkter")
            case .challenges: ATHLTHLocalization.choose(english: "Challenges", norwegian: "Utfordringer")
            case .matches: ATHLTHLocalization.choose(english: "Club matches", norwegian: "Klubboppgjør")
            case .requests: ATHLTHLocalization.choose(english: "Membership requests", norwegian: "Forespørsler om medlemskap")
            }
        }

        var detail: String {
            switch self {
            case .replies: ATHLTHLocalization.choose(english: "When someone answers something you made",
                                                     norwegian: "Når noen svarer på noe du har laget")
            case .posts: ATHLTHLocalization.choose(english: "Everything written in the club",
                                                   norwegian: "Alt som skrives i klubben")
            case .chat: ATHLTHLocalization.choose(english: "Off: only when you are mentioned",
                                                  norwegian: "Av: bare når du blir nevnt")
            case .events: ATHLTHLocalization.choose(english: "When a session is planned",
                                                    norwegian: "Når en økt blir planlagt")
            case .challenges: ATHLTHLocalization.choose(english: "New challenges and this week's start",
                                                        norwegian: "Nye utfordringer og når ukens starter")
            case .matches: ATHLTHLocalization.choose(english: "New matches and results",
                                                     norwegian: "Nye oppgjør og resultater")
            case .requests: ATHLTHLocalization.choose(english: "When someone wants to join",
                                                      norwegian: "Når noen vil bli med")
            }
        }
    }

    enum Preset: String, CaseIterable, Identifiable {
        case all, important, silent
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: ATHLTHLocalization.choose(english: "Everything", norwegian: "Alt")
            case .important: ATHLTHLocalization.choose(english: "Most important", norwegian: "Det viktigste")
            case .silent: ATHLTHLocalization.choose(english: "Silent", norwegian: "Stille")
            }
        }

        var symbol: String {
            switch self {
            case .all: "bell.badge.fill"
            case .important: "star.fill"
            case .silent: "bell.slash.fill"
            }
        }
    }

    /// How long the club can be paused.
    enum Pause: String, CaseIterable, Identifiable {
        case hour, eightHours, morning, week
        var id: String { rawValue }

        var title: String {
            switch self {
            case .hour: ATHLTHLocalization.choose(english: "1 hour", norwegian: "1 time")
            case .eightHours: ATHLTHLocalization.choose(english: "8 hours", norwegian: "8 timer")
            case .morning: ATHLTHLocalization.choose(english: "Until tomorrow", norwegian: "Til i morgen")
            case .week: ATHLTHLocalization.choose(english: "1 week", norwegian: "1 uke")
            }
        }

        func end(from now: Date, calendar: Calendar = .current) -> Date {
            switch self {
            case .hour: return now.addingTimeInterval(3_600)
            case .eightHours: return now.addingTimeInterval(8 * 3_600)
            case .morning:
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
                return calendar.date(bySettingHour: 7, minute: 0, second: 0, of: tomorrow)
                    ?? now.addingTimeInterval(86_400)
            case .week: return calendar.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(604_800)
            }
        }
    }

    var muted = false
    var off: Set<Topic> = []
    var pausedUntil: Date?

    func isOn(_ topic: Topic) -> Bool {
        // Requests are answered by those who run the club, also when it is silent.
        (topic == .requests || !muted) && !off.contains(topic)
    }

    mutating func set(_ topic: Topic, on: Bool) {
        if topic != .requests && muted {
            // Turning one topic on in a silent club keeps the others silent.
            muted = false
            off.formUnion(Topic.member)
        }
        if on { off.remove(topic) } else { off.insert(topic) }
        if Topic.member.allSatisfy(off.contains) {
            muted = true
            off.subtract(Topic.member)
        }
    }

    var preset: Preset? {
        if muted { return .silent }
        let quiet = off.subtracting([.requests])
        if quiet.isEmpty { return .all }
        return quiet == Topic.chatty ? .important : nil
    }

    mutating func apply(_ preset: Preset) {
        let requests = off.intersection([.requests])
        muted = preset == .silent
        off = requests.union(preset == .important ? Topic.chatty : [])
    }

    func isPaused(at now: Date) -> Bool { pausedUntil.map { $0 > now } ?? false }
}

struct CommunityGroupNotificationPreferenceRecord: Codable, Hashable {
    let groupID: UUID
    let userID: UUID
    let choices: ATHLTHClubNotificationChoices
    let updatedAt: Date

    var mode: String { choices.muted ? "muted" : "all" }

    private enum CodingKeys: String, CodingKey {
        case groupID = "group_id"
        case userID = "user_id"
        case mode, posts, replies, chat, events, challenges, matches, requests
        case mutedUntil = "muted_until"
        case updatedAt = "updated_at"
    }

    private static let columns: [(ATHLTHClubNotificationChoices.Topic, CodingKeys)] = [
        (.posts, .posts), (.replies, .replies), (.chat, .chat), (.events, .events),
        (.challenges, .challenges), (.matches, .matches), (.requests, .requests)
    ]

    init(groupID: UUID, userID: UUID, choices: ATHLTHClubNotificationChoices, updatedAt: Date) {
        self.groupID = groupID
        self.userID = userID
        self.choices = choices
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        groupID = try row.decode(UUID.self, forKey: .groupID)
        userID = try row.decode(UUID.self, forKey: .userID)
        updatedAt = try row.decode(Date.self, forKey: .updatedAt)
        var read = ATHLTHClubNotificationChoices()
        read.muted = try row.decode(String.self, forKey: .mode) == "muted"
        read.pausedUntil = try row.decodeIfPresent(Date.self, forKey: .mutedUntil)
        for (topic, key) in Self.columns {
            let on = try row.decodeIfPresent(Bool.self, forKey: key) ?? true
            if !on { read.off.insert(topic) }
        }
        choices = read
    }

    func encode(to encoder: Encoder) throws {
        var row = encoder.container(keyedBy: CodingKeys.self)
        try row.encode(groupID, forKey: .groupID)
        try row.encode(userID, forKey: .userID)
        try row.encode(mode, forKey: .mode)
        for (topic, key) in Self.columns {
            try row.encode(!choices.off.contains(topic), forKey: key)
        }
        // Written also when empty, so that a pause can be ended early.
        if let until = choices.pausedUntil {
            try row.encode(until, forKey: .mutedUntil)
        } else {
            try row.encodeNil(forKey: .mutedUntil)
        }
        try row.encode(updatedAt, forKey: .updatedAt)
    }
}

/// Notifications from one club.
struct CommunityGroupNotificationSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var groups: CommunityGroupStore

    let group: CommunityGroupRecord

    @State private var choices = ATHLTHClubNotificationChoices()
    @State private var saved = ATHLTHClubNotificationChoices()
    @State private var loaded = false
    @State private var saving = false
    @State private var failed = false
    @State private var phoneBlocks = false

    private var club: CommunityGroupRecord { groups.group(for: group.id) ?? group }
    private var accent: Color { club.clubTheme.forest }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if phoneBlocks { blockedCard }
                    presets
                    pauseCard
                    topics
                    if groups.canManage(club) {
                        section(tr("For those who run the club", "For deg som styrer klubben"), [.requests])
                    }
                    alwaysCard
                    ATHLTHClubReminderToggle(group: club)
                        .padding(16)
                        .athlthPlanCard()
                    if failed {
                        Label(tr("Your choice was not saved. Check your connection and try again.",
                                 "Valget ble ikke lagret. Sjekk nettet og prøv igjen."), systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPremiumCanvas(accent: accent.opacity(0.14)))
            .navigationTitle(tr("Notifications", "Varslinger"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        .tint(accent)
        .onAppear {
            guard !loaded else { return }
            choices = groups.notificationChoices(in: group.id)
            saved = choices
            loaded = true
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            phoneBlocks = status == .denied
        }
    }

    private var blockedCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.slash").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("This device blocks notifications from ATHLTH", "Denne enheten stopper varsler fra ATHLTH"))
                    .font(.subheadline.weight(.semibold))
                Button(tr("Open Settings", "Åpne Innstillinger")) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .athlthPlanCard()
    }

    private var presets: some View {
        HStack(spacing: 8) {
            ForEach(ATHLTHClubNotificationChoices.Preset.allCases) { preset in
                let selected = choices.preset == preset
                Button {
                    change { $0.apply(preset) }
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: preset.symbol).font(.title3)
                        Text(preset.title)
                            .font(.footnote.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 78)
                    .background(selected ? AnyShapeStyle(club.clubTheme.gradient) : AnyShapeStyle(ATHLTHPlanDesign.surface),
                                in: .rect(cornerRadius: 20))
                    .contentShape(.rect(cornerRadius: 20))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var pauseCard: some View {
        let paused = choices.isPaused(at: Date())
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: paused ? "moon.zzz.fill" : "moon.zzz").foregroundStyle(accent)
                Text(paused ? pausedText : tr("Take a break", "Ta en pause"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if paused {
                    Button(tr("End break", "Avslutt")) { change { $0.pausedUntil = nil } }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
            if !paused {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ATHLTHClubNotificationChoices.Pause.allCases) { pause in
                            Button { change { $0.pausedUntil = pause.end(from: Date()) } } label: {
                                Text(pause.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(accent.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .disabled(choices.muted)
                .opacity(choices.muted ? 0.45 : 1)
            }
        }
        .padding(16)
        .athlthPlanCard()
    }

    private var pausedText: String {
        let end = choices.pausedUntil ?? Date()
        let time = Calendar.current.isDateInToday(end)
            ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute())
        return tr("On a break until \(time)", "Pause til \(time)")
    }

    private var topics: some View {
        section(tr("Tell me about", "Si fra om"), ATHLTHClubNotificationChoices.Topic.member)
    }

    private func section(_ title: String, _ topics: [ATHLTHClubNotificationChoices.Topic]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHClubKicker(text: title).padding(.leading, 6)
            VStack(spacing: 0) {
                ForEach(topics) { topic in
                    Toggle(isOn: Binding(
                        get: { choices.isOn(topic) },
                        set: { on in change { $0.set(topic, on: on) } }
                    )) {
                        HStack(spacing: 12) {
                            Image(systemName: topic.symbol)
                                .foregroundStyle(accent)
                                .frame(width: 36, height: 36)
                                .background(accent.opacity(0.08), in: .rect(cornerRadius: 10))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(topic.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Text(topic.detail)
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    if topic != topics.last { Divider() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .athlthPlanCard()
        }
    }

    private var alwaysCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("Always arrives", "Kommer uansett"), systemImage: "checkmark.shield")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(tr("Changes to sessions and challenges you have joined, being picked for a team, and invitations. Mentions with @ follow Settings → Notifications.",
                    "Endringer i økter og utfordringer du er med på, når du blir tatt ut på et lag, og invitasjoner. Når noen nevner deg med @, styres det i Innstillinger → Varslinger."))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard()
    }

    private func change(_ edit: (inout ATHLTHClubNotificationChoices) -> Void) {
        edit(&choices)
        failed = false
        guard !saving else { return }
        saving = true
        // Not tied to the view, so closing the page never loses the last tap.
        Task {
            while choices != saved {
                let next = choices
                guard await groups.saveNotificationChoices(next, groupID: group.id) else {
                    choices = saved
                    failed = true
                    break
                }
                saved = next
            }
            saving = false
        }
    }
}
