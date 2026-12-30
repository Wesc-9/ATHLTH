import SwiftUI

/// Size, audience, weekly repeat and pace groups for a new workout.
struct TrainTogetherAudienceCard: View {
    @ObservedObject var hub: TrainTogetherSocialHubStore

    @Binding var format: TrainTogetherFormat
    @Binding var visibility: TrainTogetherVisibility
    @Binding var audienceGroupID: UUID?
    @Binding var repeatWeekly: Bool
    @Binding var paceGroups: [TrainTogetherPaceGroup]

    @State private var askingAdult = false
    @State private var pendingAudience = TrainTogetherVisibility.everyone

    var body: some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "Format", norwegian: "Format")) {
            ForEach(TrainTogetherFormat.allCases) { value in
                TrainTogetherFormatRow(format: value, selected: format == value) {
                    format = value
                }
            }

            Text(ATHLTHLocalization.choose(english: "Who can see it", norwegian: "Hvem kan se den"))
                .font(.headline)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(audiences) { value in
                        TrainTogetherChip(title: value.title, selected: visibility == value, navy: true) {
                            choose(value)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            if visibility == .club && hub.clubs.count > 1 {
                Picker(ATHLTHLocalization.choose(english: "Club", norwegian: "Klubb"), selection: $audienceGroupID) {
                    ForEach(hub.clubs) { club in
                        Text(club.name).tag(UUID?.some(club.id))
                    }
                }
            }
            Text(explanation)
                .font(.caption)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(ATHLTHLocalization.choose(english: "Repeat every week", norwegian: "Gjenta hver uke"),
                   isOn: $repeatWeekly)
                .font(.subheadline.weight(.semibold))
                .tint(ATHLTHTrainTogetherDesign.accent)

            if format == .event {
                TrainTogetherPaceGroupEditor(groups: $paceGroups)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .alert(
            ATHLTHLocalization.choose(english: "Beyond your friends", norwegian: "Utenfor vennene dine"),
            isPresented: $askingAdult
        ) {
            Button(ATHLTHLocalization.choose(english: "I am 18 or older", norwegian: "Jeg er 18 år eller eldre"),
                   action: confirmAdult)
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Inviting people you don't know is only for adults.",
                norwegian: "Å invitere folk du ikke kjenner er bare for voksne."))
        }
    }

    private var audiences: [TrainTogetherVisibility] {
        TrainTogetherVisibility.allCases.filter { $0 != .club || !hub.clubs.isEmpty }
    }

    private var explanation: String {
        switch visibility {
        case .friends:
            return ATHLTHLocalization.choose(english: "Friends and the people you invite can see it.",
                                             norwegian: "Venner og de du inviterer kan se den.")
        case .extended:
            return ATHLTHLocalization.choose(english: "Friends, their friends and the people you invite can see it.",
                                             norwegian: "Venner, vennene deres og de du inviterer kan se den.")
        case .club:
            return ATHLTHLocalization.choose(english: "Members of the club and the people you invite can see it.",
                                             norwegian: "Medlemmene i klubben og de du inviterer kan se den.")
        case .everyone:
            return ATHLTHLocalization.choose(
                english: "Everyone on ATHLTH can find it. The exact meeting point is only shown to those joining.",
                norwegian: "Alle på ATHLTH kan finne den. Nøyaktig møtested vises bare til dem som blir med.")
        }
    }

    private func choose(_ value: TrainTogetherVisibility) {
        if value.requiresAdult && !hub.adultConfirmed {
            pendingAudience = value
            askingAdult = true
            return
        }
        visibility = value
        if value == .club && audienceGroupID == nil {
            audienceGroupID = hub.clubs.first?.id
        }
    }

    private func confirmAdult() {
        visibility = pendingAudience
        Task { await hub.confirmAdult() }
    }
}

struct TrainTogetherFormatRow: View {
    let format: TrainTogetherFormat
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: format.systemImage)
                    .foregroundStyle(selected ? ATHLTHSetupStyle.champagne : ATHLTHTrainTogetherDesign.accent)
                    .frame(width: 40, height: 40)
                    .background(selected ? Color.white.opacity(0.12) : ATHLTHTrainTogetherDesign.accentSoft,
                                in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(format.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? Color.white : ATHLTHTrainTogetherDesign.ink)
                    Text(format.subtitle)
                        .font(.caption)
                        .foregroundStyle(selected ? Color.white.opacity(0.72) : ATHLTHTrainTogetherDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? ATHLTHSetupStyle.champagne : ATHLTHTrainTogetherDesign.secondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                if selected {
                    shape.fill(ATHLTHSetupStyle.midnightFill)
                } else {
                    shape.strokeBorder(ATHLTHPlanDesign.accent.opacity(0.24), lineWidth: 1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

struct TrainTogetherPaceGroupEditor: View {
    @Binding var groups: [TrainTogetherPaceGroup]

    private static let letters = ["A", "B", "C", "D", "E", "F"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Pace groups (optional)", norwegian: "Fartsgrupper (valgfritt)"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach($groups) { $group in
                HStack(spacing: 8) {
                    Text(group.id)
                        .font(.subheadline.weight(.bold))
                        .frame(width: 26)
                    TextField(ATHLTHLocalization.choose(english: "Name", norwegian: "Navn"), text: $group.label)
                        .textFieldStyle(.roundedBorder)
                    TextField(ATHLTHLocalization.choose(english: "5:30 /km", norwegian: "5:30 /km"), text: $group.pace)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 110)
                    Button(ATHLTHLocalization.choose(english: "Remove group", norwegian: "Fjern gruppe"),
                           systemImage: "minus.circle.fill") {
                        remove(group.id)
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
            if groups.count < Self.letters.count {
                Button(ATHLTHLocalization.choose(english: "Add pace group", norwegian: "Legg til fartsgruppe"),
                       systemImage: "plus", action: add)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .tint(ATHLTHTrainTogetherDesign.accent)
    }

    private func add() {
        guard let letter = Self.letters.first(where: { letter in !groups.contains { $0.id == letter } }) else { return }
        groups.append(TrainTogetherPaceGroup(id: letter, label: "", pace: ""))
    }

    private func remove(_ id: String) {
        groups.removeAll { $0.id == id }
    }
}
