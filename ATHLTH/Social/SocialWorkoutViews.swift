import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Compact optional partner selector for every Quick Train setup.
/// Mutual friends use the live lobby; new contacts receive a DM invitation.
struct WorkoutFriendPicker: View {
    @EnvironmentObject private var social: SocialStore
    @Binding var selectedFriendIDs: Set<UUID>

    @State private var showingAllFriends = false
    @State private var isExpanded = false
    @State private var searchText = ""
    @State private var remotePartners: [SocialProfileCard] = []

    var maximumPartners = 5
    var invitationTitle: String? = nil
    var mutualOnly = false
    var editOnly = false
    var requiredFriendID: UUID? = nil

    init(selectedFriendIDs: Binding<Set<UUID>>, maximumPartners: Int = 5,
         invitationTitle: String? = nil, mutualOnly: Bool = false,
         initiallyExpanded: Bool = false, editOnly: Bool = false,
         requiredFriendID: UUID? = nil) {
        _selectedFriendIDs = selectedFriendIDs
        self.maximumPartners = maximumPartners
        self.invitationTitle = invitationTitle
        self.mutualOnly = mutualOnly
        self.editOnly = editOnly
        self.requiredFriendID = requiredFriendID
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    private var highlightedPartners: [SocialProfileCard] {
        let chosen = social.resolvedQuickTrainPartners(selectedFriendIDs)
        let others = social.trainingPartners.filter {
            !selectedFriendIDs.contains($0.userID)
        }
        return chosen + Array(others.prefix(max(0, (mutualOnly ? 5 : maximumPartners) - chosen.count)))
    }

    private var searchablePartners: [SocialProfileCard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        let selected = social.resolvedQuickTrainPartners(selectedFriendIDs)
        let pool = query.count >= 2
            ? remotePartners + selected + social.trainingPartners
            : selected + social.trainingPartners
        var seen = Set<UUID>()
        return pool.filter { profile in
            guard (!mutualOnly || social.isMutualFollow(profile.userID)),
                  seen.insert(profile.userID).inserted else { return false }
            return query.count < 2 ||
                profile.resolvedName.localizedStandardContains(query) ||
                (profile.username ?? "").localizedStandardContains(query)
        }
    }

    var selectedFriends: [SocialProfileCard] {
        social.resolvedQuickTrainPartners(selectedFriendIDs)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                if editOnly {
                    showingAllFriends = true
                    return
                }
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "person.2")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accent)
                    Text(invitationTitle ?? ATHLTHLocalization.choose(
                        english: "Training partner (optional)",
                        norwegian: "Treningspartner (valgfritt)"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 4)
                    Text(selectedFriendIDs.isEmpty
                         ? ATHLTHLocalization.choose(
                             english: "Add", norwegian: "Legg til"
                         )
                         : ATHLTHLocalization.format(
                             english: "%d selected",
                             norwegian: "%d valgt",
                             selectedFriendIDs.count
                         ))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.accent)
                    if editOnly {
                        Text(ATHLTHLocalization.choose(english: "Edit", norwegian: "Endre"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accent)
                    } else {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Expand or collapse training partner options",
                norwegian: "Vis eller skjul valg av treningspartner"
            ))

            if editOnly && !selectedFriends.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(selectedFriends) { friend in
                            HStack(spacing: 6) {
                                ATHLTHSocialStatusAvatar(profile: friend, size: 34)
                                Text(friend.resolvedName).font(.caption.weight(.medium)).lineLimit(1)
                            }
                        }
                    }
                }
            }
            if isExpanded && !editOnly {
                HStack(alignment: .top, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 9) {
                        Button {
                            selectedFriendIDs.removeAll()
                        } label: {
                            partnerTile(
                                title: invitationTitle == nil
                                    ? ATHLTHLocalization.choose(
                                        english: "Just me", norwegian: "Bare meg"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "None", norwegian: "Ingen"
                                    ),
                                systemImage: "person.fill",
                                selected: selectedFriendIDs.isEmpty
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(
                            selectedFriendIDs.isEmpty ? [.isSelected] : []
                        )

                        ForEach(highlightedPartners) { friend in
                            Button {
                                toggle(friend)
                            } label: {
                                VStack(spacing: 6) {
                                    ATHLTHSocialStatusAvatar(
                                        profile: friend,
                                        size: 46
                                    )
                                    .frame(width: 54, height: 46)
                                    Text(friend.resolvedName)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(ATHLTHPlanDesign.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .frame(width: 77)
                                .padding(.vertical, 7)
                                .background(
                                    selectedFriendIDs.contains(friend.userID)
                                        ? ATHLTHPlanDesign.selectedSurface
                                        : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 15)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15)
                                        .stroke(
                                            selectedFriendIDs.contains(friend.userID)
                                                ? ATHLTHPlanDesign.accent
                                                : Color.clear,
                                            lineWidth: 1.5
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(
                                !(mutualOnly && maximumPartners == 1) &&
                                selectedFriendIDs.count >= maximumPartners &&
                                !selectedFriendIDs.contains(friend.userID)
                            )
                            .accessibilityLabel(friend.resolvedName)
                            .accessibilityAddTraits(
                                selectedFriendIDs.contains(friend.userID)
                                    ? [.isSelected] : []
                            )
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollClipDisabled()

                Button {
                    showingAllFriends = true
                } label: {
                    partnerTile(
                        title: ATHLTHLocalization.choose(
                            english: "Others", norwegian: "Andre"
                        ),
                        systemImage: "person.2.fill",
                        selected: false
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Find more ATHLTH athletes",
                    norwegian: "Finn flere ATHLTH-brukere"
                ))
            }

            if social.trainingPartners.isEmpty && selectedFriendIDs.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Tap Others to search for athletes.",
                    norwegian: "Trykk Andre for å søke etter brukere."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
            } else if !selectedFriendIDs.isEmpty {
                Text(invitationTitle == nil
                    ? ATHLTHLocalization.choose(
                        english: "Mutual friends join a live lobby. New contacts receive a workout invitation in a message request.",
                        norwegian: "Gjensidige venner inviteres til lobbyen. Nye kontakter får øktinvitasjonen i en meldingsforespørsel."
                    )
                    : ATHLTHLocalization.choose(
                        english: "Selected athletes will be invited in Messages when the workout is published.",
                        norwegian: "Valgte personer får invitasjon i Meldinger når økten publiseres."
                    ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
            }
        }
        .sheet(isPresented: $showingAllFriends) {
            NavigationStack {
                List {
                    if requiredFriendID == nil {
                    Section {
                        Button {
                            selectedFriendIDs.removeAll()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.fill")
                                    .font(.title3)
                                    .frame(width: 45, height: 45)
                                    .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                                Text(invitationTitle == nil
                                    ? ATHLTHLocalization.choose(
                                        english: "Just me", norwegian: "Bare meg"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "None", norwegian: "Ingen"
                                    ))
                                .font(.subheadline.weight(.semibold))
                                Spacer()
                                if selectedFriendIDs.isEmpty {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(ATHLTHPlanDesign.accent)
                                }
                            }
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    }
                    Section {
                        if searchablePartners.isEmpty {
                            Text(ATHLTHLocalization.choose(
                                english: "No matches. Search by name or @username.",
                                norwegian: "Ingen treff. Søk på navn eller @brukernavn."
                            ))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        ForEach(searchablePartners) { friend in
                            Button {
                                toggle(friend)
                            } label: {
                                HStack(spacing: 12) {
                                    ATHLTHSocialStatusAvatar(profile: friend, size: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(friend.resolvedName)
                                            .font(.subheadline.weight(.semibold))
                                        if !friend.usernameLabel.isEmpty {
                                            Text(friend.usernameLabel)
                                                .font(.caption)
                                                .foregroundStyle(ATHLTHTheme.mutedText)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName:
                                        selectedFriendIDs.contains(friend.userID)
                                        ? "checkmark.circle.fill" : "circle"
                                    )
                                    .foregroundStyle(ATHLTHPlanDesign.accent)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .disabled(
                                friend.userID == requiredFriendID || (!(mutualOnly && maximumPartners == 1) &&
                                selectedFriendIDs.count >= maximumPartners &&
                                !selectedFriendIDs.contains(friend.userID))
                            )
                        }
                    } header: {
                        Text(ATHLTHLocalization.choose(
                            english: "Athletes", norwegian: "Personer"
                        ))
                    } footer: {
                        Text(mutualOnly ? ATHLTHLocalization.choose(
                            english: "Choose up to \(maximumPartners) mutual training partners.",
                            norwegian: "Velg opptil \(maximumPartners) gjensidige treningspartnere."
                        ) : ATHLTHLocalization.choose(
                            english: "Choose up to \(maximumPartners) athletes. New contacts receive a message request.",
                            norwegian: "Velg opptil \(maximumPartners) personer. Nye kontakter får en meldingsforespørsel."
                        ))
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(
                    text: $searchText,
                    prompt: ATHLTHLocalization.choose(
                        english: "Name or @username",
                        norwegian: "Navn eller @brukernavn"
                    )
                )
                .task(id: searchText) {
                    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                    guard !mutualOnly, query.count >= 2 else {
                        remotePartners = []
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    let results = await social.searchQuickTrainPartners(query)
                    guard !Task.isCancelled else { return }
                    remotePartners = results
                }
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Choose training partners",
                    norwegian: "Velg treningspartnere"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Done", norwegian: "Ferdig"
                        )) {
                            showingAllFriends = false
                        }
                    }
                }
            }
        }
    }

    private func partnerTile(
        title: String, systemImage: String, selected: Bool
    ) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.accent)
                .frame(width: 46, height: 46)
                .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
        }
        .frame(width: 77)
        .padding(.vertical, 7)
        .background(
            selected ? ATHLTHPlanDesign.selectedSurface : Color.clear,
            in: RoundedRectangle(cornerRadius: 15)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .stroke(
                    selected ? ATHLTHPlanDesign.accent : Color.clear,
                    lineWidth: 1.5
                )
        }
    }

    private func toggle(_ friend: SocialProfileCard) {
        guard friend.userID != social.currentUserID,
              !mutualOnly || social.isMutualFollow(friend.userID) else { return }
        if selectedFriendIDs.contains(friend.userID) {
            guard friend.userID != requiredFriendID else { return }
            selectedFriendIDs.remove(friend.userID)
        } else if mutualOnly && maximumPartners == 1 {
            selectedFriendIDs = [friend.userID]
        } else if selectedFriendIDs.count < maximumPartners {
            social.rememberQuickTrainPartner(friend)
            selectedFriendIDs.insert(friend.userID)
        }
    }
}

struct WorkoutSocialModePicker: View {
    @Binding var mode: SocialWorkoutParticipationMode

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ATHLTHLocalization.choose(
                english: "HOW ARE YOU TRAINING?", norwegian: "HVORDAN TRENER DERE?"
            ))
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)

            ForEach(SocialWorkoutParticipationMode.allCases) { option in
                let selected = mode == option
                Button {
                    mode = option
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: option.systemImage)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(selected ? Color.white : ATHLTHTrainTogetherDesign.accent)
                            .frame(width: 40, height: 40)
                            .background(
                                selected ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.accentSoft,
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option == .physical ? option.title : ATHLTHLocalization.choose(
                                english: "Different locations", norwegian: "Hver for seg"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                            Text(option == .physical ? ATHLTHLocalization.choose(
                                english: "Meet at the same place.", norwegian: "Møt hverandre på samme sted."
                            ) : ATHLTHLocalization.choose(
                                english: "Same workout, with live progress from different places.",
                                norwegian: "Samme økt fra ulike steder, med live fremdrift."
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 6)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                    .background(selected ? ATHLTHTrainTogetherDesign.accentSoft : ATHLTHTrainTogetherDesign.surface,
                                in: RoundedRectangle(cornerRadius: 15))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15)
                            .strokeBorder(selected ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.outline,
                                          lineWidth: selected ? 1.2 : 0.7)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }
}


private extension View {
}
