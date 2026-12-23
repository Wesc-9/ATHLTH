import SwiftUI
import Supabase

struct ATHLTHAdminSupportReportsView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var reports: [Report] = []
    @State private var loading = false
    @State private var error: String?
    @State private var filter = "all"
    @State private var hasMore = true

    private struct Report: Decodable, Identifiable {
        let id: UUID
        let created_at: String
        let kind: String
        let subject: String
        let message: String
        let username: String
        let reply_email: String?
        let app_version: String
        let build: String
        let device: String
        let os_version: String
        let diagnostic: String?
        let diagnostic_received_at: String?
        let status: String
        let notification_status: String
    }
    private struct Request: Encodable {
        let action: String
        var offset: Int? = nil
        var id: UUID? = nil
        var status: String? = nil
    }
    private struct Page: Decodable { let reports: [Report] }
    private struct Receipt: Decodable { let updated: Bool }

    var body: some View {
        List {
            if session.currentRole.canAccessControlCenter {
                Picker("Vis", selection: $filter) {
                    Text("Alle").tag("all")
                    Text("Krasj").tag("crash")
                    Text("Ytelse").tag("performance")
                    Text("Tilbakemeldinger").tag("feedback")
                }.pickerStyle(.segmented)
                if let error { Text(error).foregroundStyle(.secondary) }
                ForEach(reports.filter { filter == "all" || $0.kind == filter }) { report in
                    NavigationLink {
                        detail(report)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(report.subject).font(.headline)
                            Text(kindTitle(report.kind) + " · " + statusTitle(report.status))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            Text(report.app_version + " (" + report.build + ") · @" + report.username)
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 5)
                    }
                }
                if reports.isEmpty && !loading && error == nil {
                    ContentUnavailableView("Ingen rapporter", systemImage: "checkmark.shield")
                }
                if loading { ProgressView() }
                if hasMore && !reports.isEmpty && !loading {
                    Button("Last flere") { Task { await load(reset: false) } }
                }
            } else { ContentUnavailableView("Begrenset tilgang", systemImage: "lock") }
        }
        .navigationTitle("Rapporter")
        .refreshable { await load(reset: true) }
        .task(id: session.profile.userID) {
            reports = []; await load(reset: true)
        }
    }

    private func detail(_ original: Report) -> some View {
        let report = reports.first(where: { $0.id == original.id }) ?? original
        return List {
            Section("Rapport") {
                Text(report.subject).font(.headline)
                Text(report.message).textSelection(.enabled)
                LabeledContent("Type", value: kindTitle(report.kind))
                LabeledContent("Mottatt", value: report.created_at)
                LabeledContent("Referanse", value: report.id.uuidString)
                LabeledContent("Bruker", value: "@" + report.username)
                if let email = report.reply_email { LabeledContent("Svaradresse", value: email) }
            }
            Section("Teknisk") {
                LabeledContent("App", value: report.app_version + " (" + report.build + ")")
                LabeledContent(ATHLTHLocalization.choose(english: "Device", norwegian: "Enhet"), value: report.device)
                LabeledContent("OS", value: report.os_version)
                if let stack = report.diagnostic {
                    if let date = report.diagnostic_received_at { LabeledContent("Logg mottatt", value: date) }
                    ShareLink(item: stack) { Label("Eksporter teknisk logg", systemImage: "square.and.arrow.up") }
                    Text(stack).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                } else { Text("Ingen teknisk stack vedlagt").foregroundStyle(.secondary) }
            }
            Section("Oppfølging") {
                LabeledContent("Status", value: statusTitle(report.status))
                LabeledContent("E-postvarsel", value: report.notification_status)
                ForEach(["new", "reviewing", "resolved"], id: \.self) { status in
                    Button(statusTitle(status)) { Task { await update(report.id, status: status) } }
                        .disabled(loading || report.status == status)
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Rapport")
    }

    private func kindTitle(_ kind: String) -> String {
        switch kind { case "crash": ATHLTHLocalization.choose(english: "Crash", norwegian: "Krasj"); case "performance": ATHLTHLocalization.choose(english: "Performance", norwegian: "Ytelse"); default: ATHLTHLocalization.choose(english: "Feedback", norwegian: "Tilbakemelding") }
    }
    private func statusTitle(_ status: String) -> String {
        switch status { case "reviewing": ATHLTHLocalization.choose(english: "Under review", norwegian: "Undersøkes"); case "resolved": ATHLTHLocalization.choose(english: "Resolved", norwegian: "Løst"); default: ATHLTHLocalization.choose(english: "New", norwegian: "Ny") }
    }
    @MainActor private func load(reset: Bool) async {
        guard !loading, session.currentRole.canAccessControlCenter else { return }
        let owner = session.profile.userID
        loading = true; error = nil
        defer { loading = false }
        do {
            let result: Page = try await SupabaseEnvironment.client.functions.invoke("submit-support-report",
                options: FunctionInvokeOptions(body: Request(action: "list", offset: reset ? 0 : reports.count)))
            guard session.profile.userID == owner, session.currentRole.canAccessControlCenter else { reports = []; return }
            if reset { reports = result.reports } else { reports += result.reports.filter { item in !reports.contains { $0.id == item.id } } }
            hasMore = result.reports.count == 25
        } catch { self.error = ATHLTHLocalization.choose(english: "Couldn't load reports. Try again.", norwegian: "Kunne ikke hente rapporter. Prøv igjen.") }
    }
    @MainActor private func update(_ id: UUID, status: String) async {
        guard !loading, session.currentRole.canAccessControlCenter else { return }
        loading = true; error = nil
        do {
            let receipt: Receipt = try await SupabaseEnvironment.client.functions.invoke("submit-support-report",
                options: FunctionInvokeOptions(body: Request(action: "update", id: id, status: status)))
            guard receipt.updated else { loading = false; error = ATHLTHLocalization.choose(english: "Couldn't update the report.", norwegian: "Kunne ikke oppdatere rapporten."); return }
            loading = false
            await load(reset: true)
        } catch { loading = false; self.error = ATHLTHLocalization.choose(english: "Couldn't update the report.", norwegian: "Kunne ikke oppdatere rapporten.") }
    }
}
