import SwiftUI

/// One writer for the account's social privacy, shared by the privacy page
/// and the profile page so neither can save over the other with old values.
@MainActor
final class ATHLTHPrivacyDraft: ObservableObject {
    @Published private(set) var value: SocialPrivacySettings?
    @Published private(set) var saving = false
    @Published private(set) var saveError: String?

    func load(from social: SocialStore) async {
        guard !saving else { return }
        if social.privacy == nil { await social.refresh() }
        guard !saving else { return }
        value = social.privacy
    }

    /// Mirrors a value that has already been confirmed by the account.
    func accept(_ confirmed: SocialPrivacySettings) {
        value = confirmed
    }

    func update(
        _ updated: SocialPrivacySettings, social: SocialStore,
        settings: AppSettingsStore, realtime: ATHLTHRealtimeSocialStore
    ) {
        guard updated != value else { return }
        if !updated.shareRecentActivity || updated.profileVisibility == "private" {
            if let userID = social.currentUserID {
                FriendFeedSharingPreference.setEnabled(false, userID: userID)
            }
            settings.autoPublishCompletedWorkouts = false
        }
        value = updated
        save(social: social, settings: settings, realtime: realtime)
    }

    func save(
        social: SocialStore, settings: AppSettingsStore,
        realtime: ATHLTHRealtimeSocialStore
    ) {
        saveError = nil
        guard !saving, value != nil else { return }
        saving = true

        // Keep one writer alive when navigating away. Edits made during a
        // request are coalesced into the next write, never sent concurrently.
        Task { @MainActor in
            defer { saving = false }
            while let snapshot = value {
                let result = await social.updatePrivacy(snapshot)
                if case .failure(let error) = result {
                    saveError = error.localizedDescription
                    return
                }
                guard value == snapshot else { continue }

                // Only mirror the final confirmed values locally. This also
                // avoids triggering core-privacy observers with stale values.
                if let visibility = ProfileVisibility(rawValue: snapshot.profileVisibility) {
                    settings.profileVisibility = visibility
                }
                settings.shareTrainingPresence = snapshot.shareTrainingPresence
                await realtime.configureOnlinePresence(
                    appIsActive: true,
                    enabled: snapshot.showOnlineStatus
                )
                value = social.privacy ?? snapshot
                return
            }
        }
    }
}

enum ATHLTHProfileVisibilityChoice {
    static let all = ["private", "friends", "public"]

    static func title(_ value: String) -> String {
        switch value {
        case "public": return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        case "friends": return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        default: return ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
        }
    }

    static func symbol(_ value: String) -> String {
        switch value {
        case "public": return "globe"
        case "friends": return "person.2.fill"
        default: return "lock.fill"
        }
    }

    static func explanation(_ value: String) -> String {
        switch value {
        case "public":
            return ATHLTHLocalization.choose(
                english: "Everyone can open your profile. Friends see more than others.",
                norwegian: "Alle kan åpne profilen din. Venner ser mer enn andre.")
        case "friends":
            return ATHLTHLocalization.choose(
                english: "Only friends can open your profile. Others see your name and photo.",
                norwegian: "Bare venner kan åpne profilen din. Andre ser navn og bilde.")
        default:
            return ATHLTHLocalization.choose(
                english: "Nobody else can open your profile. Others see your name and photo. Friends can also see who you follow and who follows you.",
                norwegian: "Ingen andre kan åpne profilen din. Andre ser navn og bilde. Venner kan også se hvem du følger, og hvem som følger deg.")
        }
    }
}

extension ATHLTHProfileSharedSection {
    var symbol: String {
        switch self {
        case .achievements: return "rosette"
        case .gear: return "shoeprints.fill"
        case .competitions: return "trophy.fill"
        case .trainingProfile: return "hexagon"
        case .mostTrained: return "chart.bar.fill"
        case .clubs: return "person.3.fill"
        case .workouts: return "figure.run"
        case .photos: return "photo.on.rectangle.angled"
        }
    }
}

extension ATHLTHProfileSection {
    var symbol: String {
        switch self {
        case .records: return "medal.fill"
        case .activity: return "calendar"
        case .pets: return "pawprint.fill"
        case .trophies: return "rosette"
        case .gear, .competitions, .trainingProfile, .mostTrained, .clubs, .workouts, .moments:
            return shared?.symbol ?? "square.grid.2x2"
        }
    }

    /// The card a visitor sees for this section. The training profile is only
    /// drawn on the athlete's own profile, so it is never offered to others.
    var shared: ATHLTHProfileSharedSection? {
        switch self {
        case .trophies: return .achievements
        case .gear: return .gear
        case .competitions: return .competitions
        case .trainingProfile: return .trainingProfile
        case .mostTrained: return .mostTrained
        case .clubs: return .clubs
        case .workouts: return .workouts
        case .moments: return .photos
        case .records, .activity, .pets: return nil
        }
    }
}

/// The three ways a profile can be open, each with its own page. Looking at a
/// page changes nothing; the athlete puts it in use with its button.
enum ATHLTHProfileAccessTab: String, CaseIterable, Identifiable {
    case friends, publicAccess = "public", privateAccess = "private"

    var id: String { rawValue }
    var title: String { ATHLTHProfileVisibilityChoice.title(rawValue) }
    /// Whose eyes the page and its preview use. Nobody opens a private profile.
    var audience: ATHLTHProfileAudience? {
        switch self {
        case .friends: .friend
        case .publicAccess: .publicViewer
        case .privateAccess: nil
        }
    }
}

/// The single place to arrange the profile and decide what others see.
struct ATHLTHCustomizeProfileView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var privacy: ATHLTHPrivacyDraft
    var onLayoutChanged: ((ATHLTHProfileLayout) -> Void)?

    /// Nil until the athlete picks a page; then it no longer follows the setting.
    @State private var chosenTab: ATHLTHProfileAccessTab?
    @State private var layout = ATHLTHProfileLayout()
    @State private var hidden: Set<String>?
    @State private var savingSection = false
    @State private var sectionsFailed = false
    @State private var showingPreview = false

    init(privacy: ATHLTHPrivacyDraft? = nil,
         onLayoutChanged: ((ATHLTHProfileLayout) -> Void)? = nil) {
        _privacy = StateObject(wrappedValue: privacy ?? ATHLTHPrivacyDraft())
        self.onLayoutChanged = onLayoutChanged
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var owner: UUID { session.profile.userID }
    private var visibility: String { privacy.value?.profileVisibility ?? "private" }
    private var tab: ATHLTHProfileAccessTab {
        chosenTab ?? privacy.value.flatMap { ATHLTHProfileAccessTab(rawValue: $0.profileVisibility) } ?? .friends
    }

    var body: some View {
        List {
            Section {
                identityCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                Picker(tr("Profile access", "Tilgang til profilen"),
                       selection: Binding(get: { tab }, set: { chosenTab = $0 })) {
                    ForEach(ATHLTHProfileAccessTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                if tab.audience != nil {
                    Button { showingPreview = true } label: {
                        Label(tr("See preview", "Se forhåndsvisning"), systemImage: "eye")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.surface)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(ATHLTHPlanDesign.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    // Wait until a changed switch is saved, so the preview is right.
                    .disabled(privacy.value == nil || privacy.saving || savingSection)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("athlth-profile-preview")
                }
            }

            accessSection
            switch tab {
            case .friends: friendSections
            case .publicAccess: publicSections
            case .privateAccess: privateSections
            }

            if privacy.saveError != nil || sectionsFailed { errorSection }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle(tr("Customize profile", "Tilpass profil"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ATHLTHOwnProfileLayoutView(layout: $layout, onSave: saveLayout)
                } label: {
                    Text(tr("My view", "Min visning"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                .accessibilityIdentifier("athlth-profile-my-view")
            }
        }
        .onChange(of: owner) { _, _ in chosenTab = nil }
        .task(id: owner) {
            let loaded = ATHLTHProfileLayout.load(owner: owner)
            layout = .init(order: loaded.sections, hidden: loaded.hidden)
            hidden = nil
            await privacy.load(from: social)
            await loadSections()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await loadSections() } }
        }
        .sheet(isPresented: $showingPreview) { ATHLTHProfileAudiencePreview(audience: tab.audience ?? .friend) }
        .accessibilityIdentifier("athlth-customize-profile")
    }

    // MARK: Identity

    private var identityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                SocialAvatar(profile: .init(
                    userID: owner, username: session.profile.username,
                    displayName: session.profile.displayName, bio: nil,
                    avatarURL: session.profile.avatarURL?.absoluteString,
                    profileVisibility: visibility, createdAt: nil, updatedAt: nil
                ), size: 54)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.profile.displayName)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .lineLimit(1)
                    if !session.profile.username.isEmpty {
                        Text("@" + session.profile.username)
                            .font(.caption).foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    if tab.audience != nil, !session.profile.bio.isEmpty {
                        Text(session.profile.bio)
                            .font(.caption).foregroundStyle(.white.opacity(0.86))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: tab.audience == nil ? "lock.fill" : "eye.fill")
                    .accessibilityHidden(true)
                Text(audienceExplanation)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.ink, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var audienceExplanation: String {
        switch tab {
        case .friends:
            return tr("This is what friends see when they open your profile.",
                      "Dette ser venner når de åpner profilen din.")
        case .publicAccess:
            return tr("This is what people who are not your friends see.",
                      "Dette ser de som ikke er venner med deg.")
        case .privateAccess:
            return tr("Others only see your name and photo.", "Andre ser bare navn og bilde.")
        }
    }

    // MARK: Layout

    private func saveLayout() {
        guard session.signedIn else { return }
        AccountLocalStorage.write(layout, name: "profileLayout", userID: owner)
        onLayoutChanged?(layout)
    }

    // MARK: Friends

    private var friendCards: [ATHLTHProfileSharedSection] {
        layout.sections.compactMap(\.shared).filter { $0 != .trainingProfile }
    }

    @ViewBuilder private var friendSections: some View {
        if privacy.value == nil || (hidden == nil && !sectionsFailed) {
            loadingSection
        } else {
            Section {
                toggleRow("number", tr("Workouts and kilometres", "Økter og kilometer"),
                          tr("The totals below your name", "Tallene under navnet ditt"),
                          isOn: privacyBinding(\.shareWorkoutTotals))
                toggleRow("target", tr("Training focus", "Treningsfokus"),
                          tr("The line below your username", "Linjen under brukernavnet ditt"),
                          isOn: focusBinding)
                ForEach(friendCards) { section in
                    friendRow(section)
                    if section == .achievements, isShown(.achievements) { achievementRows }
                }
            } header: {
                Text(tr("Friends can see", "Venner kan se"))
            } footer: {
                Text(tr("Hiding a card does not remove workouts you have already shared in the feed.",
                        "Å skjule et kort fjerner ikke økter du allerede har delt i feeden."))
            }
        }
    }

    @ViewBuilder private func friendRow(_ section: ATHLTHProfileSharedSection) -> some View {
        let needsWorkoutSharing = section == .photos && privacy.value?.shareRecentActivity != true
        toggleRow(
            section.symbol, section.title,
            needsWorkoutSharing
                ? tr("Turn on workout sharing under Sharing & privacy first",
                     "Slå først på deling av økter under Deling og personvern")
                : section == .mostTrained ? tr("Also visible to the public", "Vises også offentlig") : nil,
            isOn: Binding(
                get: { !needsWorkoutSharing && isShown(section) },
                set: { show in setShown(show, section: section) }
            )
        )
        .disabled(hidden == nil || savingSection || needsWorkoutSharing)
    }

    @ViewBuilder private var achievementRows: some View {
        Group {
            subToggle(tr("Trophies", "Troféer"), \.shareTrophyCabinet)
            subToggle(tr("Running records", "Løperekorder"), \.shareRunningPRs)
            subToggle(tr("Strength records", "Styrkerekorder"), \.shareStrengthPRs)
            subToggle(tr("Other performance records", "Andre prestasjoner"), \.sharePerformanceStats)
        }
    }

    // MARK: Public

    @ViewBuilder private var publicSections: some View {
        if privacy.value == nil || (hidden == nil && !sectionsFailed) {
            loadingSection
        } else {
            Section {
                fixedRow("person.crop.circle", tr("Name, photo and bio", "Navn, bilde og bio"), visible: true)
                fixedRow("person.2.fill", tr("Followers and following", "Følgere og følger"), visible: true)
                friendRowPublicMostTrained
                if visibility == "public" {
                NavigationLink {
                    ATHLTHProfileShareView(link: .init(id: owner))
                } label: {
                    HStack(spacing: 12) {
                        rowIcon("square.and.arrow.up", active: true)
                        Text(tr("Share profile", "Del profil"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    .frame(minHeight: 40)
                }
                }
            } header: {
                Text(tr("Everyone can see", "Alle kan se"))
            }
            Section {
                ForEach(friendCards.filter { $0 != .mostTrained }) { section in
                    fixedRow(section.symbol, section.title, visible: false)
                }
            } header: {
                Text(tr("Friends only", "Bare for venner"))
            } footer: {
                Text(tr("These cards are never shown to people who are not your friends.",
                        "Disse kortene vises aldri for andre enn vennene dine."))
            }
        }
    }

    private var friendRowPublicMostTrained: some View {
        toggleRow(
            ATHLTHProfileSharedSection.mostTrained.symbol,
            ATHLTHProfileSharedSection.mostTrained.title,
            tr("Applies to friends too", "Gjelder også for venner"),
            isOn: Binding(
                get: { isShown(.mostTrained) },
                set: { show in setShown(show, section: .mostTrained) }
            )
        )
        .disabled(hidden == nil || savingSection)
    }

    // MARK: Shared rows

    /// Whether this page is in use, and the button that puts it in use.
    private var accessSection: some View {
        let inUse = visibility == tab.rawValue
        return Section {
            HStack(spacing: 12) {
                rowIcon(ATHLTHProfileVisibilityChoice.symbol(tab.rawValue), active: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(accessTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(ATHLTHProfileVisibilityChoice.explanation(tab.rawValue))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if privacy.value == nil {
                    ProgressView()
                } else if inUse {
                    Label(tr("In use", "I bruk"), systemImage: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.vitality)
                        .fixedSize()
                } else {
                    Button(tr("Use", "Ta i bruk")) {
                        let choice = tab
                        chosenTab = choice
                        privacyBinding(\.profileVisibility, fallback: "private").wrappedValue = choice.rawValue
                    }
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.surface)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 34)
                    .background(ATHLTHPlanDesign.ink, in: Capsule())
                    .fixedSize()
                    .accessibilityLabel(tr("Use: ", "Ta i bruk: ") + accessTitle)
                    .accessibilityIdentifier("athlth-profile-use-access")
                }
            }
            .frame(minHeight: 40)
        }
    }

    private var accessTitle: String {
        switch tab {
        case .friends: tr("Open to friends", "Åpen for venner")
        case .publicAccess: tr("Public profile", "Offentlig profil")
        case .privateAccess: tr("Private profile", "Privat profil")
        }
    }

    // MARK: Private

    private var privateSections: some View {
        Section {
            fixedRow("person.crop.circle", tr("Name and photo", "Navn og bilde"), visible: true)
            fixedRow("person.2.fill", tr("Followers and following, for friends", "Følgere og følger, for venner"), visible: true)
        } header: {
            Text(tr("Others can see", "Andre kan se"))
        } footer: {
            Text(tr("Your choices under Friends and Public are kept for when you open the profile again.",
                    "Valgene dine under Venner og Offentlig blir husket til du åpner profilen igjen."))
        }
    }

    private var loadingSection: some View {
        Section {
            ProgressView().frame(maxWidth: .infinity, minHeight: 60)
        }
    }

    private var errorSection: some View {
        Section {
            Label(tr("Could not save or load your choices.", "Kunne ikke lagre eller hente valgene dine."),
                  systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.red)
            Button(tr("Try again", "Prøv igjen")) {
                if privacy.saveError != nil {
                    privacy.save(social: social, settings: settings, realtime: realtime)
                }
                Task { await loadSections() }
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    private func rowIcon(_ symbol: String, active: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(active ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk)
            .frame(width: 34, height: 34)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    private func toggleRow(_ symbol: String, _ title: String, _ detail: String?,
                           isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                rowIcon(symbol, active: isOn.wrappedValue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.ink)
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(minHeight: 40)
    }

    private func subToggle(_ title: String, _ key: WritableKeyPath<SocialPrivacySettings, Bool>) -> some View {
        Toggle(title, isOn: privacyBinding(key))
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.leading, 46)
    }

    private func fixedRow(_ symbol: String, _ title: String, visible: Bool) -> some View {
        HStack(spacing: 12) {
            rowIcon(symbol, active: visible)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(visible ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 6)
            Image(systemName: visible ? "eye" : "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
        .accessibilityValue(visible ? tr("Visible", "Synlig") : tr("Friends only", "Bare for venner"))
    }

    // MARK: State

    private func privacyBinding(_ key: WritableKeyPath<SocialPrivacySettings, Bool>) -> Binding<Bool> {
        privacyBinding(key, fallback: false)
    }

    private func privacyBinding<Value>(
        _ key: WritableKeyPath<SocialPrivacySettings, Value>, fallback: Value
    ) -> Binding<Value> {
        Binding(
            get: { privacy.value?[keyPath: key] ?? fallback },
            set: { newValue in
                guard var updated = privacy.value else { return }
                updated[keyPath: key] = newValue
                privacy.update(updated, social: social, settings: settings, realtime: realtime)
            }
        )
    }

    /// Training focus has an audience instead of a switch. Here it is for friends.
    private var focusBinding: Binding<Bool> {
        let audience = privacyBinding(\.trainingFocusVisibility, fallback: "private")
        return Binding(get: { audience.wrappedValue != "private" },
                       set: { audience.wrappedValue = $0 ? "friends" : "private" })
    }

    private func isShown(_ section: ATHLTHProfileSharedSection) -> Bool {
        guard let hidden, !hidden.contains(section.rawValue) else { return false }
        return section != .gear || privacy.value?.shareGear == true
    }

    private func setShown(_ show: Bool, section: ATHLTHProfileSharedSection) {
        // Gear also has an account-wide sharing choice. One switch controls both.
        if section == .gear, var updated = privacy.value, updated.shareGear != show {
            updated.shareGear = show
            privacy.update(updated, social: social, settings: settings, realtime: realtime)
        }
        guard let before = hidden, before.contains(section.rawValue) == show else { return }
        var after = before
        if show { after.remove(section.rawValue) } else { after.insert(section.rawValue) }
        hidden = after
        savingSection = true
        let account = owner
        Task { @MainActor in
            defer { savingSection = false }
            do {
                try await ATHLTHSharedProfileService.setVisible(show, section: section, owner: account)
                sectionsFailed = false
            } catch {
                guard account == owner else { return }
                hidden = before
                sectionsFailed = true
            }
        }
    }

    private func loadSections() async {
        guard !savingSection, session.signedIn else { return }
        let account = owner
        do {
            let loaded = try await ATHLTHSharedProfileService.hiddenSections(owner: account)
            guard !Task.isCancelled, account == owner, !savingSection else { return }
            hidden = loaded
            sectionsFailed = false
        } catch {
            guard !Task.isCancelled, account == owner else { return }
            sectionsFailed = true
        }
    }
}

/// The order and cards on the athlete's own profile. Others are not affected.
struct ATHLTHOwnProfileLayoutView: View {
    @Binding var layout: ATHLTHProfileLayout
    let onSave: () -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        List {
            Section {
                ForEach(layout.order) { section in
                    row(section, isHidden: layout.hidden.contains(section))
                }
                .onMove { source, target in
                    layout.order.move(fromOffsets: source, toOffset: target)
                    onSave()
                }
            } header: {
                Text(tr("Cards on my profile", "Kort på profilen min"))
            } footer: {
                Text(tr("Drag to change the order. Tap the eye to hide a card from your own view. What others see is controlled under Friends and Public.",
                        "Dra for å endre rekkefølge. Trykk på øyet for å skjule et kort for deg selv. Hva andre ser, styrer du under Venner og Offentlig."))
            }
            Section {
                Button(tr("Reset layout", "Tilbakestill oppsett")) {
                    layout = .init()
                    onSave()
                }
                .font(.subheadline.weight(.medium))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .environment(\.editMode, .constant(.active))
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle(tr("My view", "Min visning"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ section: ATHLTHProfileSection, isHidden: Bool) -> some View {
        Button {
            if isHidden { layout.hidden.remove(section) } else { layout.hidden.insert(section) }
            onSave()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: section.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isHidden ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.accentInk)
                    .frame(width: 34, height: 34)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isHidden ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.ink)
                Spacer(minLength: 6)
                Image(systemName: isHidden ? "eye.slash" : "eye")
                    .font(.subheadline)
                    .foregroundStyle(isHidden ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.accentInk)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isHidden ? tr("Hidden", "Skjult") : tr("Visible", "Synlig"))
    }
}

/// Current value on one line with the choices in a native menu.
struct ATHLTHPrivacyMenu: View {
    let label: String
    let options: [(value: String, title: String)]
    @Binding var selection: String

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.title).tag($0.value) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(options.first { $0.value == selection }?.title ?? "–")
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Capsule())
        }
        .accessibilityLabel(label)
        .accessibilityValue(options.first { $0.value == selection }?.title ?? "")
    }
}

/// The visible way into the page, used on the profile and in the settings.
struct ATHLTHCustomizeProfileRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 38, height: 38)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ATHLTHLocalization.choose(english: "Customize profile", norwegian: "Tilpass profil"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHLocalization.choose(
                    english: "Choose what friends and the public see",
                    norwegian: "Velg hva venner og andre ser"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
        .contentShape(Rectangle())
    }
}
