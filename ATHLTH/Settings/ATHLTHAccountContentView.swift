import SwiftUI

/// Whether the account has everything from this phone.
enum ATHLTHAccountContentState: Equatable {
    case checking
    case upToDate(Date)
    case offline
    case waiting

    /// Every part must have been checked since the app was opened. The oldest check decides.
    static func overall(isChecking: Bool, isOnline: Bool, hasProblem: Bool, checks: [Date?]) -> Self {
        if isChecking { return .checking }
        guard isOnline else { return .offline }
        let dates = checks.compactMap { $0 }
        guard !hasProblem, dates.count == checks.count, let oldest = dates.min() else { return .waiting }
        return .upToDate(oldest)
    }
}

/// What the athlete has with them after signing in on a new phone, and what
/// stays on this one.
struct ATHLTHAccountContentView: View {
    @EnvironmentObject private var library: ATHLTHAccountLibrarySyncStore

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ATHLTHSettingsScreen(
            title: tr("Follows your account", "Følger kontoen"),
            subtitle: tr("Sign in on a new phone, and this is there.",
                         "Logg inn på en ny telefon, så er dette på plass.")
        ) {
            ATHLTHAccountSyncCard(library: library, libraryStatus: library.status)
            onAccountGroup
            onPhoneGroup
            backupGroup
        }
    }

    private var onAccountGroup: some View {
        ATHLTHSettingsGroup(title: tr("On your account", "På kontoen")) {
            PremiumSettingsCard {
                item("calendar", tr("Plans and workouts", "Planer og økter"),
                     tr("Plans, single workouts and saved workouts", "Planer, enkeltøkter og lagrede økter"))
                SettingsDivider()
                item("dumbbell", tr("Your own exercises", "Egne øvelser"),
                     tr("With pictures, intervals and running workouts", "Med bilder, intervaller og løpeøkter"))
                SettingsDivider()
                item("map", tr("Routes and places", "Ruter og steder"),
                     tr("Saved routes, training places and meeting points", "Lagrede ruter, treningssteder og møtepunkter"))
                SettingsDivider()
                item("target", tr("Goals and strength history", "Mål og styrkehistorikk"),
                     tr("Your goals and completed strength workouts", "Målene dine og fullførte styrkeøkter"))
                SettingsDivider()
                item("shoe", tr("Gear, pets and races", "Utstyr, kjæledyr og løp"),
                     tr("With gear service and your food and drink plan", "Med service på utstyr og plan for mat og drikke"))
                SettingsDivider()
                item("person.crop.circle", tr("Profile and settings", "Profil og innstillinger"),
                     tr("Also Audio Coach and whether the calendar is on", "Også Audio Coach og om kalenderen er på"))
            }
        }
    }

    private var onPhoneGroup: some View {
        ATHLTHSettingsGroup(title: tr("Stays on this phone", "Blir på denne telefonen")) {
            PremiumSettingsCard {
                item("video", tr("Your own exercise videos", "Egne øvelsesvideoer"),
                     tr("Pictures follow your account, videos do not", "Bilder følger kontoen, men ikke videoer"))
                SettingsDivider()
                item("book.closed", tr("Cycle diary", "Syklusdagbok"),
                     tr("Kept only here", "Lagres bare her"))
                SettingsDivider()
                item("bubble.left", tr("Conversations with Coach", "Samtaler med Coach"),
                     tr("Kept only here", "Lagres bare her"))
                SettingsDivider()
                item("note.text", tr("Notes in plans", "Notater i planer"),
                     tr("Can be part of a cloud backup", "Kan være med i en sikkerhetskopi"))
                SettingsDivider()
                item("heart.text.square", tr("Apple Health and GPS tracks", "Apple Health og GPS-spor"),
                     tr("Apple Health follows iCloud if you have turned that on", "Apple Health følger iCloud hvis du har slått på det"))
            }
        }
    }

    private var backupGroup: some View {
        PremiumSettingsCard {
            NavigationLink { ATHLTHCloudBackupView() } label: {
                PremiumSettingsRow(
                    icon: "clock.arrow.circlepath", iconTint: ATHLTHTheme.accentDeep,
                    iconBackground: ATHLTHTheme.premiumGoldSoft,
                    title: tr("Cloud backup", "Sikkerhetskopiering"),
                    subtitle: tr("Go back to an earlier version", "Gå tilbake til en tidligere versjon")
                ) {
                    Image(systemName: "chevron.right").foregroundStyle(ATHLTHTheme.mutedText.opacity(0.72))
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func item(_ icon: String, _ title: String, _ subtitle: String) -> some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep, iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: title, subtitle: subtitle) { EmptyView() }
            .accessibilityElement(children: .combine)
    }
}

/// The only part of the page that is redrawn while something is checked.
private struct ATHLTHAccountSyncCard: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var goals: GoalStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var exercises: ExerciseLibraryStore
    @EnvironmentObject private var running: RunningWorkoutLibraryStore
    @EnvironmentObject private var planSync: ATHLTHStudioPlanSyncStore
    @EnvironmentObject private var goalSync: ATHLTHGoalAccountSyncStore
    @EnvironmentObject private var audioSync: ATHLTHAudioCoachAccountSyncStore
    @EnvironmentObject private var strengthSync: ATHLTHStrengthAccountSyncStore
    let library: ATHLTHAccountLibrarySyncStore
    @ObservedObject var libraryStatus: ATHLTHAccountLibraryStatus

    @State private var checking = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    /// An earlier choice to keep plans off the account is never reversed without asking.
    private var plansTurnedOff: Bool { session.signedIn && !planSync.enabled && !planSync.isBusy }

    private var state: ATHLTHAccountContentState {
        var checks: [Date?] = [libraryStatus.lastSuccessfulSync, goalSync.lastSuccessfulSync,
                               strengthSync.lastSuccessfulSync, audioSync.lastSuccessfulSync]
        if !plansTurnedOff { checks.append(planSync.lastSuccessfulSync) }
        let isWorking = libraryStatus.isSyncing || goalSync.isSyncing || strengthSync.isBusy ||
            audioSync.isBusy || planSync.isBusy
        return ATHLTHAccountContentState.overall(
            // The first check after opening the app; later ones run unnoticed.
            isChecking: checking || (isWorking && checks.contains { $0 == nil }),
            isOnline: ATHLTHNetworkAvailability.permitsNetworkAttempt,
            hasProblem: goalSync.lastSyncError != nil || !planSync.conflicts.isEmpty,
            checks: checks
        )
    }

    var body: some View {
        PremiumSettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(systemName: icon)
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 50, height: 50)
                        .background(ATHLTHTheme.premiumGoldSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(ATHLTHTheme.primaryText)
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                Button {
                    Task { await check() }
                } label: {
                    HStack(spacing: 8) {
                        if checking { ProgressView().controlSize(.small) }
                        Text(tr("Sync now", "Synkroniser nå"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(checking || !session.signedIn)
                .accessibilityIdentifier("athlth-account-content-sync")
            }
            .padding(16)

            if plansTurnedOff {
                SettingsDivider()
                Button {
                    Task { await planSync.acknowledgeLegacyOptOut(session: session) }
                } label: {
                    PremiumSettingsRow(
                        icon: "calendar.badge.exclamationmark", iconTint: ATHLTHTheme.accentDeep,
                        iconBackground: ATHLTHTheme.premiumGoldSoft,
                        title: tr("Plans are not included", "Planer er ikke med"),
                        subtitle: tr("You turned this off earlier", "Du har slått det av tidligere")
                    ) {
                        Text(tr("Turn on", "Slå på"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var icon: String {
        switch state {
        case .checking: return "arrow.triangle.2.circlepath"
        case .upToDate: return "checkmark.icloud"
        case .offline: return "icloud.slash"
        case .waiting: return "icloud"
        }
    }

    private var title: String {
        switch state {
        case .checking: return tr("Syncing …", "Synkroniserer …")
        case .upToDate: return tr("Everything is up to date", "Alt er oppdatert")
        case .offline: return tr("No internet connection", "Ingen nettforbindelse")
        case .waiting: return tr("Waiting to finish", "Ikke ferdig ennå")
        }
    }

    private var detail: String {
        switch state {
        case .checking:
            return tr("This usually takes a few seconds.", "Det tar vanligvis noen sekunder.")
        case .upToDate(let date):
            let time = date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
            return tr("Last checked ", "Sist sjekket ") + time
        case .offline:
            return tr("Everything is safe on this phone and is sent when you are online again.",
                      "Alt er trygt på telefonen og sendes når du er på nett igjen.")
        case .waiting:
            return tr("Everything is safe on this phone. ATHLTH tries again by itself.",
                      "Alt er trygt på telefonen. ATHLTH prøver igjen av seg selv.")
        }
    }

    private func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        await ATHLTHAccountTrainingSyncCoordinator.synchronize(
            session: session, settings: settings, goals: goals, strength: strength,
            plans: planSync, goalSync: goalSync, audio: audioSync, history: strengthSync)
        await library.syncNow(session: session, exercises: exercises, running: running)
    }
}
