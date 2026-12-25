import SwiftUI
import UIKit

/// Settings → Connections → Calendar. The choice follows the account, access
/// is given once on every phone.
struct ATHLTHCalendarSettingsView: View {
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var calendarSync: AppleCalendarSyncStore
    @State private var isRemoving = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ATHLTHSettingsScreen(
            title: tr("Calendar", "Kalender"),
            subtitle: tr("Your workouts in the Calendar app.", "Øktene dine i Kalender-appen.")
        ) {
            connection
            ATHLTHSettingsGroup(title: tr("Time", "Tidspunkt")) {
                PremiumSettingsCard { ATHLTHUsualTrainingTimeRow() }
            }
            if calendarSync.calendarExists { removal }
        }
        .task { calendarSync.refreshAuthorizationStatus() }
        .confirmationDialog(tr("Remove the ATHLTH calendar?", "Fjerne ATHLTH-kalenderen?"),
                            isPresented: $isRemoving, titleVisibility: .visible) {
            Button(tr("Remove calendar", "Fjern kalenderen"), role: .destructive) {
                Task { await calendarSync.removeATHLTHCalendar() }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("The workouts disappear from Calendar on every device that shares it. Your plan in ATHLTH is not changed.",
                    "Øktene forsvinner fra Kalender på alle enheter som deler den. Planen din i ATHLTH endres ikke."))
        }
        .alert(tr("Calendar", "Kalender"), isPresented: Binding(
            get: { calendarSync.errorMessage != nil },
            set: { if !$0 { calendarSync.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(calendarSync.errorMessage ?? "")
        }
    }

    // MARK: Connection

    private var connection: some View {
        VStack(alignment: .leading, spacing: 10) {
            PremiumSettingsCard {
                PremiumSettingsRow(
                    icon: "calendar", iconTint: .red, iconBackground: Color.red.opacity(0.09),
                    title: tr("Show workouts in Calendar", "Vis øktene i kalenderen"),
                    subtitle: tr("Your choice follows your account", "Valget følger kontoen din")
                ) {
                    Toggle(tr("Show workouts in Calendar", "Vis øktene i kalenderen"), isOn: enabled)
                        .labelsHidden().tint(ATHLTHTheme.accentDeep).fixedSize()
                }
                if calendarSync.needsAccessOnThisPhone {
                    SettingsDivider()
                    accessRow
                } else if calendarSync.isEnabled {
                    SettingsDivider()
                    updateRow
                }
            }
            Text(tr("Planned workouts, and events, challenges and competitions you take part in. If you sign out, they stay in the calendar.",
                    "Planlagte økter, og arrangementer, utfordringer og konkurranser du er med på. Logger du ut, blir de stående i kalenderen."))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .padding(.horizontal, 16)
        }
    }

    private var enabled: Binding<Bool> {
        Binding(get: { calendarSync.isEnabled }, set: { isOn in
            if isOn {
                Task { await calendarSync.enable() }
            } else {
                calendarSync.disable()
            }
        })
    }

    private var accessRow: some View {
        Button {
            if calendarSync.accessIsBlocked {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } else {
                Task { await calendarSync.enable() }
            }
        } label: {
            PremiumSettingsRow(
                icon: "iphone", iconTint: .orange, iconBackground: Color.orange.opacity(0.12),
                title: tr("Allow access on this phone", "Gi tilgang på denne telefonen"),
                subtitle: calendarSync.accessIsBlocked
                    ? tr("Turn on Calendar for ATHLTH in iPhone Settings", "Slå på Kalendere for ATHLTH i iPhone-innstillingene")
                    : tr("Already on for your account. iPhone asks once on every phone", "Den er på for kontoen. iPhone spør én gang på hver telefon")
            ) {
                Image(systemName: calendarSync.accessIsBlocked ? "arrow.up.right" : "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText.opacity(0.72))
            }
        }
        .buttonStyle(.plain)
    }

    private var updateRow: some View {
        Button { calendarSync.requestUpdate() } label: {
            PremiumSettingsRow(
                icon: "arrow.triangle.2.circlepath", iconTint: ATHLTHTheme.accentDeep,
                iconBackground: ATHLTHTheme.premiumGoldSoft,
                title: tr("Update now", "Oppdater nå"),
                subtitle: lastUpdate
            ) {
                if calendarSync.isSyncing { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(.plain)
        .disabled(calendarSync.isSyncing)
    }

    private var lastUpdate: String {
        guard let date = calendarSync.lastSyncedAt else {
            return tr("Not updated yet", "Ikke oppdatert ennå")
        }
        return tr("Last updated ", "Sist oppdatert ") + date.formatted(date: .abbreviated, time: .shortened)
    }

    // MARK: Removal

    private var removal: some View {
        VStack(alignment: .leading, spacing: 10) {
            PremiumSettingsCard {
                Button(role: .destructive) { isRemoving = true } label: {
                    PremiumSettingsRow(
                        icon: "trash", iconTint: .red, iconBackground: Color.red.opacity(0.09),
                        title: tr("Remove the ATHLTH calendar", "Fjern ATHLTH-kalenderen"), titleColor: .red
                    ) { EmptyView() }
                }
                .buttonStyle(.plain)
            }
            Text(tr("If you only turn it off, the workouts stay, but they are no longer updated.",
                    "Slår du den bare av, blir øktene stående, men de oppdateres ikke lenger."))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .padding(.horizontal, 16)
        }
    }
}
