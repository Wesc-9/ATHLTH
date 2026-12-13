import SwiftUI

/// Non-coach device preference moved out of voice guidance.
struct ATHLTHStrengthLiveSharingSettingsView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var share = false

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ATHLTHSettingsScreen(title: tr("Live strength on iPad", "Styrkeøkt på iPad"),
                             subtitle: tr("Private live workout sharing", "Privat deling av pågående økt")) {
            PremiumSettingsCard {
                if ATHLTHDeviceRole.isIPad {
                    Text(tr("Enable sharing from ATHLTH on iPhone.", "Slå på deling i ATHLTH på iPhone."))
                        .padding(16)
                } else {
                    PremiumSettingsRow(icon: "ipad",
                        title: tr("Show active strength workout on my iPad", "Vis pågående styrkeøkt på min iPad"),
                        subtitle: tr("Same signed-in account only", "Kun samme innloggede konto")) {
                        Toggle("", isOn: Binding(get: { share }, set: { value in
                            share = value
                            let userID = session.profile.userID
                            ATHLTHPrivateLiveStrengthStatusStore.setEnabled(value, for: userID)
                            if !value {
                                Task { await ATHLTHPrivateLiveStrengthStatusStore.clear(for: userID) }
                            }
                        })).labelsHidden().tint(ATHLTHPlanDesign.accentInk)
                    }
                }
            }
            Text(tr(
                "Shares exercise names, sets, rest timer and progress with your signed-in iPad; no GPS, heart-rate or HealthKit samples.",
                "Deler øvelsesnavn, sett, pausetid og fremdrift med din innloggede iPad; ingen GPS-, puls- eller HealthKit-målinger."
            )).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .task(id: session.profile.userID) {
            share = ATHLTHPrivateLiveStrengthStatusStore.isEnabled(for: session.profile.userID)
        }
    }
}
