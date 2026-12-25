import SwiftUI

/// Opt-in cloud backup of training data. Nothing is uploaded before the
/// athlete turns it on; restoring always saves the current data first.
struct ATHLTHCloudBackupView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var backups: TrainingBackupStore
    @EnvironmentObject private var goals: GoalStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var exercises: ExerciseLibraryStore
    @EnvironmentObject private var running: RunningWorkoutLibraryStore

    @State private var confirmingEnable = false
    @State private var confirmingDelete = false
    @State private var selected: TrainingBackupSummary?
    @State private var restoreBlocked = false
    @State private var saveFailed = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var unavailable: Bool { backups.isBusy || !session.signedIn }

    var body: some View {
        ATHLTHSettingsScreen(
            title: tr("Cloud backup", "Sikkerhetskopiering"),
            subtitle: tr("Your plans, exercises, routes and goals follow your account without this. A backup lets you go back to an earlier version.",
                         "Planer, øvelser, ruter og mål følger kontoen uten dette. En sikkerhetskopi lar deg gå tilbake til en tidligere versjon.")
        ) {
            backupGroup
            if backups.enabled { copiesGroup }
            contentsGroup
            deleteGroup
        }
        .task(id: session.profile.userID) {
            guard session.signedIn, backups.enabled else { return }
            await backups.loadBackups(userID: session.profile.userID)
        }
        .confirmationDialog(
            tr("Turn on cloud backup?", "Slå på sikkerhetskopiering?"),
            isPresented: $confirmingEnable, titleVisibility: .visible
        ) {
            Button(tr("Turn on", "Slå på")) { setEnabled(true) }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("You agree that ATHLTH stores the training data listed on this page with its cloud provider, Supabase. Goals, notes and workouts can say something about your health, and saved routes contain locations. You can turn it off or delete the copies at any time.",
                    "Du godtar at ATHLTH lagrer treningsdataene som er listet på denne siden, hos skyleverandøren Supabase. Mål, notater og økter kan si noe om helsen din, og lagrede ruter inneholder posisjoner. Du kan når som helst slå av eller slette kopiene."))
        }
        .confirmationDialog(
            tr("Restore this backup?", "Gjenopprette denne sikkerhetskopien?"),
            isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
            titleVisibility: .visible
        ) {
            Button(tr("Restore", "Gjenopprett"), role: .destructive) {
                guard let backup = selected else { return }
                selected = nil
                Task { await restore(backup) }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) { selected = nil }
        } message: {
            Text(tr("The training data on this phone is replaced. What you have now is backed up first, so you can go back.",
                    "Treningsdataene på denne telefonen byttes ut. Det du har nå, sikkerhetskopieres først, så du kan gå tilbake."))
        }
        .confirmationDialog(
            tr("Delete all cloud backups?", "Slette alle sikkerhetskopier?"),
            isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button(tr("Delete cloud backups", "Slett sikkerhetskopier"), role: .destructive) {
                Task { await backups.deleteCloudBackups(userID: session.profile.userID) }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("Cloud backup is turned off for all your devices. Training data on your phone stays unchanged.",
                    "Sikkerhetskopiering slås av på alle enhetene dine. Treningsdataene på telefonen blir ikke endret."))
        }
        .alert(tr("Nothing was restored", "Ingenting ble gjenopprettet"), isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tr("The training data on this phone could not be saved first, so it was left unchanged. Contact support if this happens again.",
                    "Treningsdataene på telefonen kunne ikke lagres først, så de er ikke endret. Kontakt support hvis det skjer igjen."))
        }
        .alert(tr("Finish your workout first", "Avslutt økten først"), isPresented: $restoreBlocked) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tr("A backup can't be restored while a workout is in progress on iPhone or Apple Watch.",
                    "En sikkerhetskopi kan ikke gjenopprettes mens en økt pågår på iPhone eller Apple Watch."))
        }
    }

    private var backupGroup: some View {
        ATHLTHSettingsGroup(title: tr("Backup", "Sikkerhetskopi")) {
            PremiumSettingsCard {
                PremiumSettingsRow(
                    icon: "icloud", iconTint: ATHLTHTheme.accentDeep, iconBackground: ATHLTHTheme.premiumGoldSoft,
                    title: tr("Automatic backup", "Automatisk sikkerhetskopi"), subtitle: lastBackupText
                ) {
                    if backups.isBusy { ProgressView() }
                    Toggle(tr("Automatic backup", "Automatisk sikkerhetskopi"), isOn: Binding(
                        get: { backups.enabled },
                        set: { if $0 { confirmingEnable = true } else { setEnabled(false) } }
                    ))
                    .labelsHidden().tint(ATHLTHTheme.premiumGold).fixedSize()
                    .disabled(unavailable)
                    .accessibilityIdentifier("athlth-cloud-backup-toggle")
                }
                if backups.enabled {
                    SettingsDivider()
                    Button {
                        Task {
                            await backups.backUp(userID: session.profile.userID, force: true)
                            await backups.loadBackups(userID: session.profile.userID)
                        }
                    } label: {
                        PremiumSettingsRow(
                            icon: "arrow.clockwise.icloud", iconTint: ATHLTHTheme.accentDeep,
                            iconBackground: ATHLTHTheme.premiumGoldSoft,
                            title: tr("Back up now", "Sikkerhetskopier nå")
                        ) { EmptyView() }
                    }
                    .buttonStyle(.plain)
                    .disabled(unavailable)
                }
                detail(backups.status)
            }
        }
    }

    private var copiesGroup: some View {
        ATHLTHSettingsGroup(title: tr("Restore", "Gjenopprett")) {
            PremiumSettingsCard {
                if backups.available.isEmpty {
                    detail(tr("Your backups appear here.", "Sikkerhetskopiene dine vises her."), top: true)
                }
                ForEach(backups.available) { backup in
                    Button { select(backup) } label: {
                        PremiumSettingsRow(
                            icon: backup.device_id == backups.deviceID ? "iphone" : "clock.arrow.circlepath",
                            iconTint: ATHLTHTheme.accentDeep, iconBackground: ATHLTHTheme.premiumGoldSoft,
                            title: backup.updated_at.formatted(date: .abbreviated, time: .shortened),
                            subtitle: backup.device_id == backups.deviceID
                                ? tr("This phone", "Denne telefonen")
                                : tr("Another device or an earlier copy", "En annen enhet eller en tidligere kopi")
                        ) {
                            Text(tr("Restore", "Gjenopprett")).font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(unavailable)
                    if backup.id != backups.available.last?.id { SettingsDivider() }
                }
            }
        }
    }

    private var contentsGroup: some View {
        ATHLTHSettingsGroup(title: tr("What is backed up", "Dette blir med")) {
            PremiumSettingsCard {
                detail(tr("Included: plans with notes, goals, saved routes, your own exercises and running workouts, strength workouts, Coach preferences and summaries of runs and walks recorded on iPhone.",
                          "Med: planer med notater, mål, lagrede ruter, egne øvelser og løpeøkter, styrkeøkter, valg for Coach og oppsummering av løpe- og gåturer registrert på iPhone."), top: true)
                detail(tr("Not included: Apple Health data, heart rate, calories, recorded GPS tracks, pictures, videos and the cycle diary.",
                          "Ikke med: data fra Apple Health, puls, kalorier, registrerte GPS-spor, bilder, videoer og syklusdagboken."))
            }
        }
    }

    private var deleteGroup: some View {
        PremiumSettingsCard {
            Button { confirmingDelete = true } label: {
                PremiumSettingsRow(
                    icon: "trash", iconTint: .red, iconBackground: Color.red.opacity(0.07),
                    title: tr("Delete cloud backups", "Slett sikkerhetskopier"),
                    subtitle: tr("Removes all copies and turns backup off", "Fjerner alle kopier og slår av sikkerhetskopiering"),
                    titleColor: .red
                ) { EmptyView() }
            }
            .buttonStyle(.plain)
            .disabled(unavailable)
        }
    }

    private var lastBackupText: String {
        guard let date = backups.lastSuccessfulBackupAt else {
            return tr("No backup yet", "Ingen sikkerhetskopi ennå")
        }
        return tr("Last backup", "Sist kopiert") + ": " + date.formatted(date: .abbreviated, time: .shortened)
    }

    private func detail(_ value: String, top: Bool = false) -> some View {
        Text(value).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, top ? 14 : 0).padding(.bottom, 14)
    }

    private func setEnabled(_ value: Bool) {
        Task {
            await backups.setEnabled(value)
            if backups.enabled { await backups.loadBackups(userID: session.profile.userID) }
        }
    }

    private func select(_ backup: TrainingBackupSummary) {
        guard ATHLTHWorkoutRecordingArbiter.allowsTrainingRestore else {
            restoreBlocked = true
            return
        }
        selected = backup
    }

    private func restore(_ backup: TrainingBackupSummary) async {
        let owner = session.profile.userID
        // Commit pending plan edits first. A delayed save must not overwrite
        // the restored plan, and the safety copy should contain the edits.
        guard session.checkpointTrainingContent() else {
            saveFailed = true
            return
        }
        guard await backups.restore(backup, userID: owner, canApply: {
            session.signedIn && session.profile.userID == owner &&
                ATHLTHWorkoutRecordingArbiter.allowsTrainingRestore
        }) else {
            if !ATHLTHWorkoutRecordingArbiter.allowsTrainingRestore { restoreBlocked = true }
            return
        }
        // Every store reads its account data again from the restored files.
        session.reloadTrainingContent()
        phone.switchAccount(nil); phone.switchAccount(owner)
        goals.switchAccount(nil); goals.switchAccount(owner)
        strength.switchAccount(nil); strength.switchAccount(owner)
        exercises.switchAccount(nil); exercises.switchAccount(owner)
        running.switchAccount(nil); running.switchAccount(owner)
        await backups.loadBackups(userID: owner)
    }
}
