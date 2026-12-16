import Foundation
import Supabase
import SwiftUI
import UIKit

/// A privacy-aware contact form: the authenticated account supplies the
/// sender identity, not any editable sender/from address or mail client.
struct ATHLTHContactSupportView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var accountService: SupabaseAccountService

    @State private var subject = ""
    @State private var message = ""
    @State private var allowEmailReply = false
    @State private var sending = false
    @State private var sent = false
    @State private var errorMessage: String?
    @State private var kind: String
    @State private var attachDiagnostic = false
    @State private var pending: ATHLTHPendingSupportReport?
    @State private var showingDiscard = false
    @State private var receiptID: String?
    @State private var diagnosticSnapshot = ATHLTHMetricDeliveryObserver.reportStack
    @State private var diagnosticDate = ATHLTHMetricDeliveryObserver.reportStackDate

    private let isEquipmentFeedback: Bool

    init(initialSubject: String = "", initialMessage: String = "", isEquipmentFeedback: Bool = false, initialKind: String = "feedback") {
        _kind = State(initialValue: initialKind)
        _subject = State(initialValue: initialSubject)
        _message = State(initialValue: String(initialMessage.prefix(5000)))
        self.isEquipmentFeedback = isEquipmentFeedback
    }

    private var cleanSubject: String {
        subject.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var cleanMessage: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var senderName: String {
        let username = session.profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return username.isEmpty
            ? session.profile.displayName
            : "@\(username)"
    }

    private var canSend: Bool {
        !sending && !sent && pending == nil &&
            accountService.currentUserID != nil &&
            (4...120).contains(cleanSubject.count) &&
            (12...5000).contains(cleanMessage.count)
    }

    var body: some View {
        ZStack {
            ATHLTHPremiumCanvas(accent: ATHLTHTheme.premiumGold.opacity(0.34))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    intro
                    identityCard
                    if let pending { pendingCard(pending) }
                    if isEquipmentFeedback {
                        Label(ATHLTHLocalization.choose(
                            english: "Review the scanner details and describe the error before sending. Your photo stays on this device.",
                            norwegian: "Se over skannedetaljene og beskriv feilen før du sender. Bildet blir på enheten."
                        ), systemImage: "lock.shield")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    if !isEquipmentFeedback {
                        VStack(alignment: .leading, spacing: 12) {
                            Picker(ATHLTHLocalization.choose(english: "Report type", norwegian: "Rapporttype"), selection: $kind) {
                                Text(ATHLTHLocalization.choose(english: "Feedback", norwegian: "Tilbakemelding")).tag("feedback")
                                Text(ATHLTHLocalization.choose(english: "Crash", norwegian: "Krasj")).tag("crash")
                                Text(ATHLTHLocalization.choose(english: "Performance", norwegian: "Ytelse")).tag("performance")
                            }
                            .pickerStyle(.segmented)
                            if diagnosticSnapshot != nil && kind != "feedback" {
                                Toggle(ATHLTHLocalization.choose(english: "Attach latest technical stack", norwegian: "Legg ved siste tekniske krasj-/henglogg"), isOn: $attachDiagnostic)
                                Text(ATHLTHLocalization.choose(english: "Optional Apple diagnostic stack. May refer to an older build. No automatic upload.", norwegian: "Valgfri teknisk logg fra Apple. Kan gjelde en eldre build. Sendes ikke automatisk."))
                                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                            } else if kind != "feedback" {
                                Text(ATHLTHLocalization.choose(english: "Apple has not delivered a recent stack. You can still report the issue.", norwegian: "Apple har ikke levert en nylig teknisk logg. Du kan fortsatt melde inn feilen."))
                                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }
                        .padding(16)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
                    }
                    formCard
                    if let email = accountService.currentEmail,
                       !email.isEmpty {
                        replyOptions(email: email)
                    }
                    sendButton
                    Text(ATHLTHLocalization.choose(
                        english: "This form sends your message to ATHLTH support. Do not include passwords, health records or other sensitive details.",
                        norwegian: "Meldingen sendes til ATHLTH. Ikke del passord, helsejournaler eller andre sensitive opplysninger."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                    Link(destination: ATHLTHLegalIdentity.websiteURL) {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                            Text("ATHLTH.com")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Visit the ATHLTH website",
                        norwegian: "Besøk ATHLTHs nettside"
                    ))
                }
                .padding(18)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle(ATHLTHLocalization.choose(
            english: isEquipmentFeedback ? "Report recognition error" : "Contact us",
            norwegian: isEquipmentFeedback ? "Rapporter gjenkjenningsfeil" : "Kontakt oss"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: accountService.currentUserID) {
            pending = nil
            if let owner = accountService.currentUserID {
                pending = ATHLTHPendingSupportReport.load(owner: owner)
            }
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Discard unsent report?", norwegian: "Slette usendt rapport?"),
                            isPresented: $showingDiscard, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Discard", norwegian: "Slett"), role: .destructive) {
                if let owner = accountService.currentUserID {
                    ATHLTHPendingSupportReport.remove(owner: owner)
                    pending = nil
                }
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not send message",
                norwegian: "Kunne ikke sende meldingen"
            ),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Message sent",
                norwegian: "Meldingen er sendt"
            ),
            isPresented: $sent
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Done", norwegian: "Ferdig"
            )) {
                dismiss()
            }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Your report is securely stored in ATHLTH. Reference: " + (receiptID ?? ""),
                norwegian: "Rapporten er lagret hos ATHLTH. Referanse: " + (receiptID ?? "")
            ))
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("ATHLTH / SUPPORT")
                .font(.system(size: 10, weight: .bold))
                .tracking(2.2)
                .foregroundStyle(ATHLTHTheme.premiumGold)

            Text(ATHLTHLocalization.choose(
                english: "How can we help?",
                norwegian: "Hva kan vi hjelpe med?"
            ))
            .font(.system(size: 29, weight: .regular, design: .serif))
            .foregroundStyle(ATHLTHTheme.primaryText)

            Text(ATHLTHLocalization.choose(
                english: "Report an issue, share an idea or ask a question. No email app required.",
                norwegian: "Meld inn en feil, del et forslag eller still et spørsmål – uten å åpne e-postappen."
            ))
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private var identityCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 22))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 46, height: 46)
                .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 4) {
                Text(ATHLTHLocalization.choose(
                    english: "Sending as",
                    norwegian: "Sendes fra"
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)

                Text(senderName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .accessibilityHidden(true)
        }
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 21))
        .overlay {
            RoundedRectangle(cornerRadius: 21)
                .stroke(ATHLTHTheme.border.opacity(0.7), lineWidth: 0.8)
        }
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ATHLTHLocalization.choose(
                english: "Subject", norwegian: "Emne"
            ))
            .font(.subheadline.weight(.semibold))

            TextField(ATHLTHLocalization.choose(
                english: "What is this about?",
                norwegian: "Hva gjelder henvendelsen?"
            ), text: $subject)
            .textInputAutocapitalization(.sentences)
            .submitLabel(.next)
            .padding(13)
            .background(
                ATHLTHTheme.surfaceStone.opacity(0.6),
                in: RoundedRectangle(cornerRadius: 13)
            )
            .onChange(of: subject) { _, new in
                if new.count > 120 { subject = String(new.prefix(120)) }
            }

            Text("\(subject.count)/120")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(ATHLTHTheme.mutedText)
                .frame(maxWidth: .infinity, alignment: .trailing)

            Rectangle()
                .fill(ATHLTHTheme.divider)
                .frame(height: 0.8)

            Text(ATHLTHLocalization.choose(
                english: "Message", norwegian: "Melding"
            ))
            .font(.subheadline.weight(.semibold))

            ZStack(alignment: .topLeading) {
                if message.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "Tell us what happened or what we could improve…",
                        norwegian: "Fortell hva som skjedde, eller hva vi kan forbedre…"
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 20)
                    .allowsHitTesting(false)
                }

                TextEditor(text: $message)
                    .scrollContentBackground(.hidden)
                    .font(.subheadline)
                    .frame(minHeight: 175)
                    .padding(10)
                    .onChange(of: message) { _, new in
                        if new.count > 5000 { message = String(new.prefix(5000)) }
                    }
            }
            .background(
                ATHLTHTheme.surfaceStone.opacity(0.6),
                in: RoundedRectangle(cornerRadius: 13)
            )
            Text("\(message.count)/5000")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(ATHLTHTheme.mutedText)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(ATHLTHTheme.primaryText)
        .padding(18)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .stroke(ATHLTHTheme.border.opacity(0.70), lineWidth: 0.8)
        }
    }

    private func replyOptions(email: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle(
                ATHLTHLocalization.choose(
                    english: "Allow a reply to my account email",
                    norwegian: "Tillat svar til e-posten på kontoen min"
                ),
                isOn: $allowEmailReply
            )
            .font(.subheadline.weight(.medium))
            .tint(ATHLTHTheme.accentDeep)

            Text(allowEmailReply
                ? ATHLTHLocalization.choose(
                    english: "Your registered email will be shared with ATHLTH support to reply to this request.",
                    norwegian: "Din registrerte e-postadresse deles med ATHLTH for å kunne svare på henvendelsen."
                )
                : ATHLTHLocalization.choose(
                    english: "Off by default. Only your username identifies the sender.",
                    norwegian: "Av som standard. Kun brukernavnet identifiserer avsenderen."
                )
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(15)
        .background(ATHLTHTheme.champagneSoft.opacity(0.52),
                    in: RoundedRectangle(cornerRadius: 18))
    }

    private var sendButton: some View {
        Button {
            Task { await send() }
        } label: {
            HStack(spacing: 10) {
                Spacer()
                if sending {
                    ProgressView().tint(.white)
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "Send message",
                        norwegian: "Send melding"
                    ))
                    .font(.subheadline.weight(.semibold))
                    Image(systemName: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .frame(height: 54)
            .background(
                canSend ? ATHLTHTheme.accentDeep : ATHLTHTheme.mutedText.opacity(0.52),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Submits directly to ATHLTH without opening your email app.",
            norwegian: "Sender direkte til ATHLTH uten å åpne e-postappen."
        ))
    }

    private func pendingCard(_ saved: ATHLTHPendingSupportReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(ATHLTHLocalization.choose(english: "Report waiting to send", norwegian: "Rapport venter på innsending"), systemImage: "clock")
                .font(.headline)
            Text(saved.subject).font(.subheadline)
            Text(ATHLTHLocalization.choose(english: "The report is stored on this device for up to seven days. Retry with the same reference to avoid duplicates.", norwegian: "Rapporten er lagret på denne enheten i opptil sju dager. Prøv igjen med samme referanse for å unngå duplikater."))
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            HStack {
                Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen")) {
                    Task { await transmit(saved) }
                }.buttonStyle(.borderedProminent).disabled(sending)
                Button(ATHLTHLocalization.choose(english: "Discard", norwegian: "Slett"), role: .destructive) {
                    showingDiscard = true
                }.buttonStyle(.bordered).disabled(sending)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    @MainActor
    private func send() async {
        guard canSend, let owner = accountService.currentUserID else { return }
        let report = ATHLTHPendingSupportReport(
            expected_user_id: owner,
            request_id: UUID(),
            created_at: Date(),
            kind: kind,
            subject: cleanSubject,
            message: cleanMessage,
            allow_reply: allowEmailReply,
            app_version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            device: UIDevice.current.model,
            os_version: UIDevice.current.systemVersion,
            diagnostic: attachDiagnostic && kind != "feedback" ? diagnosticSnapshot : nil,
            diagnostic_received_at: attachDiagnostic && kind != "feedback"
                ? diagnosticDate.map { ISO8601DateFormatter().string(from: $0) } : nil
        )
        do { try report.save() } catch {
            // Keep the form intact if protected local storage is unavailable.
            errorMessage = ATHLTHLocalization.choose(english: "Could not save the report locally. Please try again.", norwegian: "Kunne ikke lagre rapporten lokalt. Prøv igjen.")
            return
        }
        pending = report
        await transmit(report)
    }

    @MainActor
    private func transmit(_ report: ATHLTHPendingSupportReport) async {
        guard !sending, accountService.currentUserID == report.expected_user_id else { return }
        sending = true
        errorMessage = nil
        defer { sending = false }
        struct SupportReceipt: Decodable { let stored: Bool; let id: String }
        do {
            let response: SupportReceipt = try await SupabaseEnvironment.client.functions.invoke(
                "submit-support-report", options: FunctionInvokeOptions(body: report))
            guard response.stored else { throw ContactError.notDelivered }
            ATHLTHPendingSupportReport.remove(owner: report.expected_user_id)
            guard accountService.currentUserID == report.expected_user_id else { return }
            pending = nil
            receiptID = response.id
            sent = true
        } catch {
            guard accountService.currentUserID == report.expected_user_id else { return }
            errorMessage = ATHLTHLocalization.choose(
                english: "Delivery could not be confirmed. The report is saved on this device; retry when connected.",
                norwegian: "Innsendingen kunne ikke bekreftes. Rapporten er lagret på denne enheten. Prøv igjen når du har nett."
            )
        }
    }

    private enum ContactError: Error {
        case notDelivered
    }
}


/// A single explicitly submitted but unconfirmed report per account. Never
/// automatically upload another account's draft or store it in iCloud backup.
private struct ATHLTHPendingSupportReport: Codable {
    let expected_user_id: UUID
    let request_id: UUID
    let created_at: Date
    let kind: String
    let subject: String
    let message: String
    let allow_reply: Bool
    let app_version: String
    let build: String
    let device: String
    let os_version: String
    let diagnostic: String?
    let diagnostic_received_at: String?

    private static func url(owner: UUID) throws -> URL {
        let directory = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        return directory.appendingPathComponent("ATHLTHPendingReport-" + owner.uuidString + ".json")
    }
    func save() throws {
        let location = try Self.url(owner: expected_user_id)
        try JSONEncoder().encode(self).write(to: location, options: [.atomic, .completeFileProtection])
    }
    static func load(owner: UUID) -> Self? {
        guard let location = try? url(owner: owner),
              let data = try? Data(contentsOf: location),
              let report = try? JSONDecoder().decode(Self.self, from: data),
              report.expected_user_id == owner else { return nil }
        guard Date().timeIntervalSince(report.created_at) < 7 * 86400 else {
            remove(owner: owner); return nil
        }
        return report
    }
    static func remove(owner: UUID) {
        guard let location = try? url(owner: owner) else { return }
        try? FileManager.default.removeItem(at: location)
    }
}
