import SwiftUI

extension Notification.Name {
    /// Posted with the Club id when this account has left or deleted a Club.
    static let athlthClubExited = Notification.Name("athlthClubExited")
}

enum ATHLTHClubExit {
    enum Mode { case leave, delete }

    struct Request: Identifiable {
        let club: CommunityGroupRecord
        let mode: Mode
        var id: String { club.id.uuidString + (mode == .leave ? ".leave" : ".delete") }
    }

    /// Members who can take over: admins first, then longest standing.
    static func successors(
        in members: [CommunityGroupMemberRecord], excluding userID: UUID?
    ) -> [CommunityGroupMemberRecord] {
        let rank = ["admin": 0, "contributor": 1, "member": 2]
        return members
            .filter { $0.userID != userID && $0.role != "owner" }
            .sorted { (rank[$0.role] ?? 3, $0.joinedAt) < (rank[$1.role] ?? 3, $1.joinedAt) }
    }

    /// Deleting a Club requires typing its name.
    static func nameMatches(_ typed: String, club: String) -> Bool {
        let name = club.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && typed.trimmingCharacters(in: .whitespacesAndNewlines)
            .compare(name, options: [.caseInsensitive]) == .orderedSame
    }
}

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

extension View {
    func athlthClubExitSheet(_ request: Binding<ATHLTHClubExit.Request?>) -> some View {
        sheet(item: request) { ATHLTHClubExitSheet(club: $0.club, mode: $0.mode) }
    }

    /// Closes a screen that belongs to a Club this account is no longer part of.
    func athlthClosesWhenClubExits(_ clubID: UUID, enabled: Bool = true) -> some View {
        modifier(ATHLTHClubExitClose(clubID: clubID, enabled: enabled))
    }
}

private struct ATHLTHClubExitClose: ViewModifier {
    let clubID: UUID
    let enabled: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: .athlthClubExited)) { note in
            if enabled, note.object as? UUID == clubID { dismiss() }
        }
    }
}

/// Leaving, handing over and deleting a Club, with the consequences spelled out.
struct ATHLTHClubExitSheet: View {
    private enum OwnerChoice { case handOver, delete }

    let club: CommunityGroupRecord
    let mode: ATHLTHClubExit.Mode

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore

    @State private var choice: OwnerChoice?
    @State private var successorID: UUID?
    @State private var staysAsAdmin = false
    @State private var typedName = ""
    @State private var loading = true
    @State private var working = false
    @State private var failure: String?

    private var current: CommunityGroupRecord { groups.group(for: club.id) ?? club }
    private var isOwner: Bool { groups.isOwner(of: current) }
    private var membersLoaded: Bool { groups.membersByGroup[club.id] != nil }
    private var pending: CommunityClubOwnerOffer? { groups.ownerOffersByGroup[club.id] }
    private var successors: [CommunityGroupMemberRecord] {
        ATHLTHClubExit.successors(in: groups.members(in: club.id), excluding: session.profile.userID)
    }
    private var accent: Color { current.clubTheme.forest }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if isOwner { ownerContent } else { memberContent }
                    if let failure {
                        Text(failure).font(.footnote).foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }.disabled(working)
                }
            }
            .safeAreaInset(edge: .bottom) { footer }
        }
        .tint(accent)
        .interactiveDismissDisabled(working)
        .task { await load() }
    }

    private func load() async {
        loading = true
        await groups.loadHubClubMembers(club.id)
        await groups.loadOwnerOffer(club.id)
        loading = false
        guard isOwner, choice == nil else { return }
        if mode == .leave {
            choice = .handOver
        } else if membersLoaded && successors.isEmpty {
            choice = .delete
        }
    }

    private var title: String {
        if isOwner && mode == .delete {
            return tr("Delete \(current.name)?", "Slette \(current.name)?")
        }
        return tr("Leave \(current.name)?", "Forlate \(current.name)?")
    }

    private var subtitle: String {
        guard isOwner else {
            return tr("Here is what happens when you leave.", "Dette skjer når du forlater klubben.")
        }
        return mode == .delete
            ? tr("You can also hand the Club over, so it lives on.", "Du kan også gi klubben videre, så den lever videre.")
            : tr("You own the Club. Someone must take over before you leave.", "Du eier klubben. Noen må ta over før du kan gå.")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: isOwner && mode == .delete ? "trash" : "rectangle.portrait.and.arrow.right")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(current.clubTheme.gradient, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.title, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    // MARK: Member

    private var rejoinText: String {
        if current.visibility != "private" && current.joinMode == "open" {
            return tr("You can join again at any time.", "Du kan bli med igjen når som helst.")
        }
        if current.joinMode == "approval" {
            return tr("To return you must send a new request.", "Vil du tilbake, må du sende en ny forespørsel.")
        }
        return tr("To return you need a new invitation.", "Vil du tilbake, må du bli invitert på nytt.")
    }

    @ViewBuilder
    private var memberContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            consequence("lock", tr("You lose access to chat, events and challenges.",
                                   "Du mister tilgang til chat, arrangementer og utfordringer."))
            consequence("text.bubble", tr("Posts and messages you wrote stay in the Club.",
                                          "Innlegg og meldinger du har skrevet blir liggende."))
            consequence("arrow.uturn.left", rejoinText)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard()

        if groups.notificationPreferencesByGroup[club.id]?.mode != "muted" {
            Button {
                perform(closes: false) {
                    let muted = await groups.setGroupNotificationMode(groupID: club.id, mode: "muted")
                    if muted { dismiss() }
                    return muted
                }
            } label: {
                Label(tr("Mute notifications instead", "Demp varslene i stedet"), systemImage: "bell.slash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(working)
        }
    }

    // MARK: Owner

    @ViewBuilder
    private var ownerContent: some View {
        if loading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 80)
        } else if !membersLoaded {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("The member list could not be loaded.", "Kunne ikke hente medlemslisten."))
                    .font(.subheadline)
                Button(tr("Try again", "Prøv igjen")) { Task { await load() } }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard()
        } else {
            choiceCard(
                .handOver, symbol: "person.crop.circle.badge.checkmark",
                title: tr("Hand the Club over", "Gi klubben videre"),
                detail: successors.isEmpty
                    ? tr("You are the only member. Invite someone first.", "Du er eneste medlem. Inviter noen først.")
                    : tr("The new owner must accept first.", "Den nye eieren må godta først."),
                enabled: !successors.isEmpty
            )
            choiceCard(
                .delete, symbol: "trash",
                title: tr("Delete the Club", "Slett klubben"),
                detail: tr("Everything is removed for every member.", "Alt fjernes for alle medlemmer."),
                enabled: true
            )
            switch choice {
            case .handOver?: handOverContent
            case .delete?: deleteContent
            case nil: EmptyView()
            }
        }
    }

    private func choiceCard(
        _ value: OwnerChoice, symbol: String, title: String, detail: String, enabled: Bool
    ) -> some View {
        Button {
            choice = value
            failure = nil
        } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(value == .delete ? Color.red : accent)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: choice == value ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(choice == value ? accent : ATHLTHPlanDesign.secondaryInk)
            }
            .padding(15)
            .athlthPlanCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || working)
        .opacity(enabled ? 1 : 0.55)
        .accessibilityAddTraits(choice == value ? .isSelected : [])
    }

    private func name(of userID: UUID) -> String {
        groups.profileCard(for: userID)?.resolvedName ?? tr("Club member", "Klubbmedlem")
    }

    @ViewBuilder
    private var handOverContent: some View {
        if let pending {
            VStack(alignment: .leading, spacing: 10) {
                Label(tr("Waiting for \(name(of: pending.toUser))", "Venter på svar fra \(name(of: pending.toUser))"),
                      systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
                Text(tr("You stay the owner until the request is accepted. It lapses after 14 days.",
                        "Du er eier til forespørselen er godtatt. Den utløper etter 14 dager."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button(tr("Withdraw request", "Trekk tilbake forespørselen"), role: .destructive) {
                    perform(closes: false) { await groups.cancelOwnershipOffer(club.id) }
                }
                .font(.subheadline.weight(.semibold))
                .disabled(working)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard()
        } else if !successors.isEmpty {
            Text(tr("Choose the new owner", "Velg ny eier"))
                .font(.system(.headline, design: .serif))
            VStack(spacing: 0) {
                ForEach(successors, id: \.userID) { member in
                    successorRow(member)
                    if member.userID != successors.last?.userID { Divider() }
                }
            }
            .padding(.horizontal, 14)
            .athlthPlanCard()
            Toggle(tr("Stay on as administrator", "Bli værende som administrator"), isOn: $staysAsAdmin)
                .font(.subheadline)
                .padding(.horizontal, 4)
        }
    }

    private func successorRow(_ member: CommunityGroupMemberRecord) -> some View {
        Button {
            successorID = member.userID
        } label: {
            HStack(spacing: 11) {
                Group {
                    if let value = groups.profileCard(for: member.userID)?.avatarURL,
                       let url = URL(string: value) {
                        ATHLTHStorageImage(url: url) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFill()
                            } else {
                                Image(systemName: "person.crop.circle.fill").resizable()
                            }
                        }
                    } else {
                        Image(systemName: "person.crop.circle.fill").resizable()
                    }
                }
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(width: 38, height: 38)
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(of: member.userID))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(member.role == "admin" ? tr("Administrator", "Administrator") : tr("Member", "Medlem"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 4)
                Image(systemName: successorID == member.userID ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(successorID == member.userID ? accent : ATHLTHPlanDesign.secondaryInk)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(successorID == member.userID ? .isSelected : [])
    }

    @ViewBuilder
    private var deleteContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            consequence("person.2", tr("All members lose the Club. They get no notification.",
                                       "Alle medlemmer mister klubben. De får ikke noe varsel."))
            consequence("bubble.left.and.bubble.right", tr("Chat, posts, events and challenges are deleted.",
                                                           "Chat, innlegg, fellesøkter og utfordringer slettes."))
            consequence("trophy", tr("The Club's library and competitions are deleted, results included.",
                                     "Klubbens bibliotek og konkurranser slettes, også resultatene."))
            consequence("exclamationmark.triangle", tr("This cannot be undone.", "Dette kan ikke angres."))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard()

        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Type \(current.name) to confirm", "Skriv \(current.name) for å bekrefte"))
                .font(.subheadline.weight(.semibold))
            TextField(current.name, text: $typedName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(13)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func consequence(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var footer: some View {
        if !isOwner {
            primaryButton(tr("Leave the Club", "Forlat klubben"), enabled: true) {
                perform(closes: true) { await groups.leave(current) }
            }
        } else if choice == .handOver, pending == nil, membersLoaded, !successors.isEmpty {
            primaryButton(
                successorID.map { tr("Send request to \(name(of: $0))", "Send forespørsel til \(name(of: $0))") }
                    ?? tr("Choose a member", "Velg et medlem"),
                enabled: successorID != nil, destructive: false
            ) {
                guard let successor = successorID else { return }
                perform(closes: false) {
                    await groups.offerOwnership(club.id, to: successor, stay: staysAsAdmin)
                }
            }
        } else if choice == .delete {
            primaryButton(tr("Delete the Club", "Slett klubben"),
                          enabled: ATHLTHClubExit.nameMatches(typedName, club: current.name)) {
                perform(closes: true) { await groups.deleteGroup(current) }
            }
        }
    }

    private func primaryButton(
        _ title: String, enabled: Bool, destructive: Bool = true, action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if working {
                    ProgressView().tint(.white)
                } else {
                    Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(destructive ? Color.red : accent, in: RoundedRectangle(cornerRadius: 16))
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || working)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(ATHLTHPlanDesign.canvas.opacity(0.96))
    }

    private func perform(closes: Bool, _ action: @escaping @MainActor () async -> Bool) {
        guard !working else { return }
        working = true
        failure = nil
        groups.errorMessage = nil
        Task {
            let succeeded = await action()
            working = false
            guard succeeded else {
                failure = groups.errorMessage
                    ?? tr("Something went wrong. Try again.", "Noe gikk galt. Prøv igjen.")
                groups.errorMessage = nil
                return
            }
            guard closes else { return }
            let clubID = club.id
            dismiss()
            // Let the sheet finish closing before the Club screen behind it goes.
            try? await Task.sleep(for: .milliseconds(350))
            NotificationCenter.default.post(name: .athlthClubExited, object: clubID)
        }
    }
}

/// Shown on the Club page to the person asked to take over, and to the owner who asked.
struct ATHLTHClubOwnershipCard: View {
    let club: CommunityGroupRecord

    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var working = false

    var body: some View {
        if let offer = groups.ownerOffersByGroup[club.id] {
            if offer.toUser == session.profile.userID {
                invitation
            } else if offer.fromUser == session.profile.userID {
                waiting(offer)
            }
        }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("Will you take over the Club?", "Vil du ta over klubben?"), systemImage: "crown")
                .font(.system(.headline, design: .serif))
            Text(tr("As owner you are responsible for \(club.name), its members and settings. Nothing changes unless you accept.",
                    "Som eier får du ansvaret for \(club.name), medlemmene og innstillingene. Ingenting endres før du godtar."))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { answer(false) } label: {
                    Text(tr("Decline", "Avslå"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
                }
                Button { answer(true) } label: {
                    Text(tr("Accept", "Godta"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(club.clubTheme.forest, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .disabled(working)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard()
    }

    private func waiting(_ offer: CommunityClubOwnerOffer) -> some View {
        let name = groups.profileCard(for: offer.toUser)?.resolvedName ?? tr("the member", "medlemmet")
        return HStack(spacing: 12) {
            Image(systemName: "clock")
                .foregroundStyle(club.clubTheme.forest)
            Text(tr("Waiting for \(name) to accept ownership", "Venter på at \(name) godtar å bli eier"))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer(minLength: 4)
            Button(tr("Withdraw", "Trekk tilbake")) {
                working = true
                Task {
                    _ = await groups.cancelOwnershipOffer(club.id)
                    working = false
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.red)
            .disabled(working)
        }
        .padding(14)
        .athlthPlanCard()
    }

    private func answer(_ accept: Bool) {
        working = true
        Task {
            _ = await groups.answerOwnershipOffer(club.id, accept: accept)
            working = false
        }
    }
}
