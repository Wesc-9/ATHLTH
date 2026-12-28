import Supabase
import SwiftUI

/// Something in a Club that a member can report to ATHLTH.
struct ATHLTHContentReportTarget: Identifiable, Equatable {
    enum Kind: String, Sendable {
        case club, post, comment, message
        case matchMessage = "match_message"
    }
    let groupID: UUID
    let kind: Kind
    let contentID: UUID
    var id: UUID { contentID }
}

enum ATHLTHContentReportReason: String, CaseIterable, Sendable {
    case spam, harassment, impersonation
    case unsafeContent = "unsafe_content"
    case other

    var title: String {
        switch self {
        case .spam: ATHLTHLocalization.choose(english: "Spam", norwegian: "Søppelpost")
        case .harassment: ATHLTHLocalization.choose(english: "Harassment or bullying", norwegian: "Trakassering eller mobbing")
        case .impersonation: ATHLTHLocalization.choose(english: "Pretending to be someone else", norwegian: "Utgir seg for å være en annen")
        case .unsafeContent: ATHLTHLocalization.choose(english: "Harmful or offensive content", norwegian: "Skadelig eller støtende innhold")
        case .other: ATHLTHLocalization.choose(english: "Something else", norwegian: "Noe annet")
        }
    }
}

private struct ATHLTHContentReportParams: Encodable, Sendable {
    let p_group_id: UUID
    let p_target_type: String
    let p_target_id: UUID
    let p_reason: String
}

private struct ATHLTHContentReportModifier: ViewModifier {
    @Binding var target: ATHLTHContentReportTarget?
    @State private var outcome: Bool?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                ATHLTHLocalization.choose(english: "Why are you reporting this?", norwegian: "Hvorfor rapporterer du dette?"),
                isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
                titleVisibility: .visible,
                presenting: target
            ) { item in
                ForEach(ATHLTHContentReportReason.allCases, id: \.self) { reason in
                    Button(reason.title) { Task { await send(item, reason) } }
                }
            }
            .alert(
                outcome == true
                    ? ATHLTHLocalization.choose(english: "Thank you", norwegian: "Takk")
                    : ATHLTHLocalization.choose(english: "Couldn't send the report", norwegian: "Kunne ikke sende rapporten"),
                isPresented: Binding(get: { outcome != nil }, set: { if !$0 { outcome = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(outcome == true
                     ? ATHLTHLocalization.choose(english: "ATHLTH will look at it. The other person is not told who reported.",
                                                 norwegian: "ATHLTH ser på saken. Den det gjelder får ikke vite hvem som rapporterte.")
                     : ATHLTHLocalization.choose(english: "Please try again later.", norwegian: "Prøv igjen senere."))
            }
    }

    @MainActor
    private func send(_ item: ATHLTHContentReportTarget, _ reason: ATHLTHContentReportReason) async {
        do {
            try await SupabaseEnvironment.client.rpc(
                "athlth_report_club_content",
                params: ATHLTHContentReportParams(p_group_id: item.groupID, p_target_type: item.kind.rawValue,
                                                  p_target_id: item.contentID, p_reason: reason.rawValue)
            ).execute()
            outcome = true
        } catch {
            outcome = false
        }
    }
}

extension View {
    func athlthContentReporting(_ target: Binding<ATHLTHContentReportTarget?>) -> some View {
        modifier(ATHLTHContentReportModifier(target: target))
    }
}
