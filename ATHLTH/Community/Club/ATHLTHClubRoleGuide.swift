import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// The roles in a club, in the words a member understands.
enum ATHLTHClubGuideRole: String, CaseIterable, Identifiable {
    case member, coach, contributor, admin, owner
    var id: String { rawValue }

    init(role: String, isCoach: Bool) {
        self = Self(rawValue: role) ?? .member
        if self == .member && isCoach { self = .coach }
    }

    var title: String {
        self == .coach ? ATHLTHClubMemberRole.title("member", isCoach: true) : ATHLTHClubMemberRole.title(rawValue)
    }

    /// The whole role in one line, also shown where a role is chosen.
    var summary: String {
        switch self {
        case .member: tr("Takes part in the club", "Er med i klubben")
        case .coach: tr("Leads the team in matches", "Leder laget i kamper")
        case .contributor: tr("Writes posts and makes content", "Skriver innlegg og lager innhold")
        case .admin: tr("Runs the club with the owner", "Styrer klubben sammen med eieren")
        case .owner: tr("Has the final say", "Har siste ord")
        }
    }
}

enum ATHLTHClubAbility: String, CaseIterable, Identifiable {
    case takePart, content, posts, weekly, team, compete, members, club, ownership
    var id: String { rawValue }

    var title: String {
        switch self {
        case .takePart: tr("Chat, sign up and join challenges", "Chatte, melde seg på og bli med på utfordringer")
        case .content: tr("Add sessions, challenges and library content", "Legge til økter, utfordringer og innhold i biblioteket")
        case .posts: tr("Write and pin posts", "Skrive og feste innlegg")
        case .weekly: tr("Make the weekly challenge", "Lage ukens utfordring")
        case .team: tr("Pick the team against other clubs", "Ta ut laget mot andre klubber")
        case .compete: tr("Start competitions and challenge other clubs", "Starte konkurranser og utfordre andre klubber")
        case .members: tr("Invite and remove members, and give roles", "Invitere, fjerne og gi roller til medlemmer")
        case .club: tr("Change the club and answer other clubs", "Endre klubben og svare andre klubber")
        case .ownership: tr("Choose admins, hand over or delete the club", "Velge administratorer, overføre eller slette klubben")
        }
    }

    /// The same rules as the server follows.
    func isAllowed(for role: ATHLTHClubGuideRole, membersCreate: Bool) -> Bool {
        switch self {
        case .takePart: true
        case .content: role != .member || membersCreate
        case .posts, .weekly: [.contributor, .admin, .owner].contains(role)
        case .team, .compete: [.coach, .admin, .owner].contains(role)
        case .members, .club: [.admin, .owner].contains(role)
        case .ownership: role == .owner
        }
    }
}

/// What a role can and cannot do. Opened by tapping a role.
struct ATHLTHClubRoleGuide: View {
    @Environment(\.dismiss) private var dismiss
    let group: CommunityGroupRecord
    @State var role: ATHLTHClubGuideRole

    private var theme: CommunityClubTheme { group.clubTheme }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ATHLTHClubGuideRole.allCases) { chip($0) }
                        }
                    }
                    Text(role.summary)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    VStack(alignment: .leading, spacing: 13) {
                        ForEach(ATHLTHClubAbility.allCases) { row($0) }
                    }
                }
                .padding(18)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Roles in the club", "Roller i klubben"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        .tint(theme.emerald)
        .presentationDetents([.medium, .large])
    }

    private func chip(_ value: ATHLTHClubGuideRole) -> some View {
        let selected = role == value
        return Button { role = value } label: {
            Text(value.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(selected ? theme.emerald : theme.emerald.opacity(0.07), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func row(_ ability: ATHLTHClubAbility) -> some View {
        let allowed = ability.isAllowed(for: role, membersCreate: group.membersCanCreateContent)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: allowed ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(allowed ? theme.emerald : ATHLTHPlanDesign.ink.opacity(0.25))
                .accessibilityHidden(true)
            Text(ability.title)
                .font(.subheadline)
                .foregroundStyle(allowed ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(allowed ? tr("Yes", "Ja") : tr("No", "Nei"))
    }
}
