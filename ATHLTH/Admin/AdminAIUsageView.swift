import SwiftUI

/// Everything the app itself does with AI runs on Apple's models, so there is no
/// provider quota to watch. This page shows their status and the admin tests.
struct AdminAIUsageView: View {
    @EnvironmentObject private var session: AppSessionStore

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Group {
            if session.currentRole.canAccessControlCenter {
                List {
                    ATHLTHIntelligenceAdminPilotView(isAdministrator: true)
                    Section(tr("On the server", "På serveren")) {
                        Label(
                            tr("Profile pictures, gear pictures and routes are checked on the server before others can see them. The check cannot run on the phone, because it must not be possible to skip.",
                               "Profilbilder, utstyrsbilder og ruter sjekkes på serveren før andre kan se dem. Sjekken kan ikke gjøres på telefonen, fordi den ikke skal kunne hoppes over."),
                            systemImage: "checkmark.shield"
                        )
                        .font(.subheadline)
                    }
                }
            } else {
                ContentUnavailableView(
                    tr("Admin access required", "Krever administratortilgang"),
                    systemImage: "lock.shield.fill"
                )
            }
        }
        .navigationTitle(tr("AI status", "AI-status"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
