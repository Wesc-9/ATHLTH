import Supabase
import SwiftUI

/// Reported Club content, for ATHLTH administrators.
struct ATHLTHAdminContentReportsView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var reports: [Report] = []
    @State private var loading = false
    @State private var error: String?
    @State private var removing: Report?

    private struct Report: Decodable, Identifiable {
        let id: UUID
        let created_at: String
        let target_type: String
        let reason: String
        let details: String?
        let club_name: String
        let snapshot: String
        let image_url: String?
        let status: String
        let reporter_username: String?
        let author_username: String?
    }
    private struct Resolution: Encodable, Sendable {
        let p_report_id: UUID
        let p_remove: Bool
    }

    var body: some View {
        List {
            if session.currentRole.canAccessControlCenter {
                if let error { Text(error).foregroundStyle(.secondary) }
                ForEach(reports) { report in
                    Section(kindTitle(report.target_type) + " · " + report.club_name) {
                        Text(report.snapshot.isEmpty ? "–" : report.snapshot).textSelection(.enabled)
                        if let raw = report.image_url, let url = URL(string: raw) {
                            ATHLTHStorageImage(url: url) { phase in
                                if case .success(let image) = phase {
                                    image.resizable().scaledToFit()
                                } else {
                                    ProgressView()
                                }
                            }
                            .frame(maxHeight: 180)
                        }
                        LabeledContent(ATHLTHLocalization.choose(english: "Reason", norwegian: "Grunn"),
                                       value: ATHLTHContentReportReason(rawValue: report.reason)?.title ?? report.reason)
                        LabeledContent(ATHLTHLocalization.choose(english: "Written by", norwegian: "Skrevet av"),
                                       value: "@" + (report.author_username ?? "–"))
                        LabeledContent(ATHLTHLocalization.choose(english: "Reported by", norwegian: "Rapportert av"),
                                       value: "@" + (report.reporter_username ?? "–"))
                        if report.status == "new" {
                            Button(report.target_type == "club"
                                   ? ATHLTHLocalization.choose(english: "Hide club", norwegian: "Skjul klubben")
                                   : ATHLTHLocalization.choose(english: "Remove content", norwegian: "Fjern innholdet"),
                                   role: .destructive) { removing = report }
                            Button(ATHLTHLocalization.choose(english: "Dismiss", norwegian: "Avvis")) {
                                Task { await resolve(report, remove: false) }
                            }
                        } else {
                            Text(report.status == "removed"
                                 ? ATHLTHLocalization.choose(english: "Removed", norwegian: "Fjernet")
                                 : ATHLTHLocalization.choose(english: "Dismissed", norwegian: "Avvist"))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(loading)
                }
                if reports.isEmpty && !loading && error == nil {
                    ContentUnavailableView(ATHLTHLocalization.choose(english: "No reports", norwegian: "Ingen rapporter"),
                                           systemImage: "checkmark.shield")
                }
                if loading { ProgressView() }
            } else {
                ContentUnavailableView(ATHLTHLocalization.choose(english: "Restricted", norwegian: "Begrenset tilgang"),
                                       systemImage: "lock")
            }
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "Reported content", norwegian: "Rapportert innhold"))
        .refreshable { await load() }
        .task(id: session.profile.userID) { reports = []; await load() }
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Remove this?", norwegian: "Fjerne dette?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { report in
            Button(ATHLTHLocalization.choose(english: "Remove", norwegian: "Fjern"), role: .destructive) {
                Task { await resolve(report, remove: true) }
            }
        }
    }

    private func kindTitle(_ kind: String) -> String {
        switch kind {
        case "club": ATHLTHLocalization.choose(english: "Club", norwegian: "Klubb")
        case "post": ATHLTHLocalization.choose(english: "Post", norwegian: "Innlegg")
        case "comment": ATHLTHLocalization.choose(english: "Comment", norwegian: "Kommentar")
        case "match_message": ATHLTHLocalization.choose(english: "Lobby message", norwegian: "Lobbymelding")
        default: ATHLTHLocalization.choose(english: "Message", norwegian: "Melding")
        }
    }

    @MainActor private func load() async {
        guard !loading, session.currentRole.canAccessControlCenter else { return }
        loading = true; error = nil
        defer { loading = false }
        do {
            reports = try await SupabaseEnvironment.client.rpc("athlth_admin_content_reports").execute().value
        } catch {
            self.error = ATHLTHLocalization.choose(english: "Couldn't load reports. Try again.", norwegian: "Kunne ikke hente rapporter. Prøv igjen.")
        }
    }

    @MainActor private func resolve(_ report: Report, remove: Bool) async {
        guard !loading, session.currentRole.canAccessControlCenter else { return }
        loading = true; error = nil
        do {
            try await SupabaseEnvironment.client.rpc("athlth_admin_resolve_content_report",
                params: Resolution(p_report_id: report.id, p_remove: remove)).execute()
            loading = false
            await load()
        } catch {
            loading = false
            self.error = ATHLTHLocalization.choose(english: "Couldn't update the report.", norwegian: "Kunne ikke oppdatere rapporten.")
        }
    }
}
