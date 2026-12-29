import SwiftUI

/// What makes a new club ready for its first members.
enum ATHLTHClubStep: String, CaseIterable, Identifiable {
    case picture, members, session, weekly
    var id: String { rawValue }

    var title: String {
        switch self {
        case .picture: ATHLTHLocalization.choose(english: "Add a picture", norwegian: "Legg til et bilde")
        case .members: ATHLTHLocalization.choose(english: "Invite the first members", norwegian: "Inviter de første medlemmene")
        case .session: ATHLTHLocalization.choose(english: "Plan the first session", norwegian: "Planlegg den første fellesøkten")
        case .weekly: ATHLTHLocalization.choose(english: "Start a weekly challenge", norwegian: "Start ukens utfordring")
        }
    }

    var symbol: String {
        switch self {
        case .picture: "photo"
        case .members: "person.badge.plus"
        case .session: "calendar.badge.plus"
        case .weekly: "trophy"
        }
    }
}

enum ATHLTHClubGettingStarted {
    static let name = "clubGettingStartedDone"

    static func finished(hasPicture: Bool, members: Int, sessions: Int, hasWeekly: Bool) -> Set<ATHLTHClubStep> {
        var done = Set<ATHLTHClubStep>()
        if hasPicture { done.insert(.picture) }
        if members > 1 { done.insert(.members) }
        if sessions > 0 { done.insert(.session) }
        if hasWeekly { done.insert(.weekly) }
        return done
    }

    static func isDone(club: UUID, userID: UUID, defaults: UserDefaults = .standard) -> Bool {
        (AccountLocalStorage.read([UUID].self, name: name, userID: userID, defaults: defaults) ?? []).contains(club)
    }

    static func finish(club: UUID, userID: UUID, defaults: UserDefaults = .standard) {
        var clubs = AccountLocalStorage.read([UUID].self, name: name, userID: userID, defaults: defaults) ?? []
        guard !clubs.contains(club) else { return }
        clubs.append(club)
        AccountLocalStorage.write(clubs, name: name, userID: userID, defaults: defaults)
    }
}

struct ATHLTHClubGettingStartedCard: View {
    let done: Set<ATHLTHClubStep>
    let theme: CommunityClubTheme
    let onOpen: (ATHLTHClubStep) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Get the club started", norwegian: "Kom i gang med klubben"))
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(ATHLTHLocalization.choose(
                        english: "\(done.count) of \(ATHLTHClubStep.allCases.count) done",
                        norwegian: "\(done.count) av \(ATHLTHClubStep.allCases.count) er gjort"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.top, -10)
                .padding(.trailing, -12)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Hide", norwegian: "Skjul"))
            }
            VStack(spacing: 0) {
                ForEach(ATHLTHClubStep.allCases) { step in
                    row(step)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func row(_ step: ATHLTHClubStep) -> some View {
        let isDone = done.contains(step)
        return Button { onOpen(step) } label: {
            HStack(spacing: 12) {
                Image(systemName: isDone ? "checkmark" : step.symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isDone ? Color.white : theme.forest)
                    .frame(width: 34, height: 34)
                    .background(isDone ? theme.emerald : theme.mint, in: Circle())
                Text(step.title)
                    .font(.subheadline.weight(isDone ? .regular : .semibold))
                    .foregroundStyle(isDone ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if !isDone {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isDone)
        .accessibilityValue(isDone ? ATHLTHLocalization.choose(english: "Done", norwegian: "Gjort") : "")
    }
}
