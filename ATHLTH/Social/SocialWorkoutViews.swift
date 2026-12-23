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

struct QuickWorkoutStartSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var settings: AppSettingsStore

    let kind: WorkoutKind
    let trainingDeviceProvider: TrainingDeviceProvider
    let watchConnected: Bool
    let onStart: (
        [SocialProfileCard],
        Set<UUID>,
        WatchAudioCoachConfiguration
    ) -> Void

    @State private var selectedFriendIDs: Set<UUID> = []
    @State private var selectedGearIDs: Set<UUID> = []
    @State private var audioCoachDraft = AudioCoachDraft()
    @State private var audioCoachLoaded = false

    private var canStart: Bool {
        trainingDeviceProvider == .appleWatch && watchConnected
    }

    private var workoutActivity: WorkoutActivity {
        switch kind {
        case .running:
            return .running
        case .walking:
            return .walking
        case .strength:
            return .strength
        case .mobility:
            return .yoga
        case .recovery, .custom:
            return .other
        }
    }

    private var deviceStatusText: String {
        switch trainingDeviceProvider {
        case .appleWatch:
            return watchConnected
                ? ATHLTHLocalization.choose(english: "Ready to start on Apple Watch.", norwegian: "Klar til start på Apple Watch.")
                : ATHLTHLocalization.choose(english: "Finish Apple Watch setup before starting this outdoor workout.", norwegian: "Fullfør oppsettet av Apple Watch før du starter denne uteøkten.")
        case .garmin:
            return ATHLTHLocalization.choose(english: "Garmin is selected. Record this workout on Garmin for now; direct Garmin sync will unlock after authorization is approved.", norwegian: "Garmin er valgt. Registrer økten på Garmin foreløpig. Direkte synkronisering kommer når tilgangen er godkjent.")
        case .none:
            return ATHLTHLocalization.choose(english: "No watch selected. ATHLTH stays fully usable, but direct outdoor workout capture is not enabled for this quick start yet.", norwegian: "Ingen klokke er valgt. ATHLTH fungerer som vanlig, men direkte registrering av uteøkter er ikke slått på for denne hurtigstarten ennå.")
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    ATHLTHCard {
                        HStack(spacing: 14) {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(ATHLTHTheme.accent)
                                .frame(width: 52, height: 52)
                                .background(
                                    ATHLTHTheme.accent.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 15)
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(kind.title)
                                    .font(.title2.bold())
                                Text(deviceStatusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }
                    }

                    if kind == .running {
                        ATHLTHCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Route")
                                        .font(.headline)
                                    Text(
                                        "Optional · create or pick a saved route before you start."
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()

                                NavigationLink {
                                    RunRouteBuilderView()
                                } label: {
                                    Label(
                                        "Create",
                                        systemImage: "map.fill"
                                    )
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .tint(ATHLTHTheme.accent)
                            }

                            NavigationLink {
                                SavedRoutesView()
                            } label: {
                                Label(
                                    "Saved Routes",
                                    systemImage: "map"
                                )
                                .font(.subheadline.weight(.semibold))
                            }
                            .padding(.top, 10)
                        }
                    }

                    AudioCoachSetupCard(
                        draft: $audioCoachDraft,
                        showRouteOptions:
                            kind == .running ||
                            kind == .walking,
                        showStructuredOptions: false
                    )

                    WorkoutGearSelectionCard(
                        selectedGearIDs: $selectedGearIDs,
                        activity: workoutActivity
                    )

                    ATHLTHCard {
                        WorkoutFriendPicker(
                            selectedFriendIDs: $selectedFriendIDs
                        )
                    }

                    Button {
                        let selected = social.resolvedQuickTrainPartners(selectedFriendIDs)

                        onStart(
                            selected,
                            selectedGearIDs,
                            audioCoachDraft.configuration()
                        )
                        dismiss()
                    } label: {
                        Label(
                            selectedFriendIDs.isEmpty
                                ? ATHLTHLocalization.choose(english: "Start Solo", norwegian: "Start alene")
                                : ATHLTHLocalization.choose(english: "Start with \(selectedFriendIDs.count) Partner\(selectedFriendIDs.count == 1 ? "" : "s")", norwegian: "Start med \(selectedFriendIDs.count) \(selectedFriendIDs.count == 1 ? "partner" : "partnere")"),
                            systemImage: "play.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(ATHLTHTheme.accent)
                    .disabled(!canStart)
                }
                .padding()
            }
            .navigationTitle("Start Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .task {
                if !audioCoachLoaded {
                    audioCoachDraft.load(from: settings)
                    audioCoachLoaded = true
                }

                if social.trainingPartners.isEmpty {
                    await social.refresh()
                }

                if gear.items.isEmpty {
                    await gear.refresh()
                }

                if selectedGearIDs.isEmpty {
                    selectedGearIDs =
                        gear.initialGearSelection(
                            for: workoutActivity
                        )
                }
            }
        }
    }
}

private struct HomeActivityVisualRecipe: Equatable {
    let palette: String
    let scene: String
    let light: String
    let motif: String
    let energy: String
    let variant: Int

    static func local(
        for workout: SocialPublishableWorkout,
        hasRoute: Bool
    ) -> HomeActivityVisualRecipe {
        let hour =
            Calendar.current.component(
                .hour,
                from: workout.startDate
            )

        let palette: String
        let light: String

        switch hour {
        case 5..<11:
            palette = "sage"
            light = "sunrise"
        case 11..<17:
            palette = "ocean"
            light = "daylight"
        case 17..<22:
            palette = "amber"
            light = "golden_hour"
        default:
            palette = "slate"
            light = "dusk"
        }

        let scene: String
        switch workout.activity {
        case .hiking:
            scene = "mountain"
        case .cycling:
            scene = "coast"
        case .walking:
            scene =
                hour >= 17 || hour < 6
                    ? "city"
                    : "forest"
        default:
            scene =
                hasRoute
                    ? "mountain"
                    : "track"
        }

        let distance =
            workout.distanceMeters ?? 0
        let energy: String =
            distance >= 10_000
                ? "energetic"
                : "steady"

        let scalarSum =
            workout.id.uuidString
                .unicodeScalars
                .reduce(0) {
                    $0 + Int($1.value)
                }

        return HomeActivityVisualRecipe(
            palette: palette,
            scene: scene,
            light: light,
            motif: hasRoute ? "route" : "pulse",
            energy: energy,
            variant: (scalarSum % 4) + 1
        )
    }
}

private struct CoachInsightPresentation: Identifiable {
    let id: UUID
    let activityTitle: String
    let date: Date
    let insight: WorkoutAIInsight
}


@MainActor
private final class HomeActivityRouteSnapshotRenderer {
    static let shared =
        HomeActivityRouteSnapshotRenderer()

    private let cache =
        NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 8
        cache.totalCostLimit =
            20 * 1_024 * 1_024
    }

    static func cacheKey(
        coordinates: [CLLocationCoordinate2D],
        singleLocation: CLLocationCoordinate2D?,
        highestPoint: CLLocationCoordinate2D?,
        highestAltitudeMeters: Double?
    ) -> String {
        let points: [CLLocationCoordinate2D]

        if !coordinates.isEmpty {
            points = sampled(
                coordinates,
                maximumCount: 14
            )
        } else if let singleLocation {
            points = [singleLocation]
        } else {
            return "activity-route-empty"
        }

        let routeKey =
            points.map {
                String(
                    format: "%.5f,%.5f",
                    $0.latitude,
                    $0.longitude
                )
            }
            .joined(separator: "|")

        let highlightKey: String
        if let highestPoint,
           let highestAltitudeMeters,
           highestAltitudeMeters.isFinite {
            highlightKey = String(
                format: "|high:%.5f,%.5f,%.0f",
                highestPoint.latitude,
                highestPoint.longitude,
                highestAltitudeMeters
            )
        } else {
            highlightKey = "|high:none"
        }

        return "premium-route-v2|" + routeKey + highlightKey
    }

    func image(
        coordinates: [CLLocationCoordinate2D],
        singleLocation: CLLocationCoordinate2D?,
        highestPoint: CLLocationCoordinate2D?,
        highestAltitudeMeters: Double?
    ) async -> UIImage? {
        guard !Task.isCancelled else {
            return nil
        }

        let key = Self.cacheKey(
            coordinates: coordinates,
            singleLocation: singleLocation,
            highestPoint: highestPoint,
            highestAltitudeMeters: highestAltitudeMeters
        ) as NSString

        if let cached = cache.object(
            forKey: key
        ) {
            return cached
        }

        let points: [CLLocationCoordinate2D]

        if coordinates.count >= 2 {
            points = Self.sampled(
                coordinates,
                maximumCount: 180
            )
        } else if let singleLocation {
            points = [singleLocation]
        } else {
            return nil
        }

        let snapshotSize =
            CGSize(width: 460, height: 285)

        do {
            let snapshot: MKMapSnapshotter.Snapshot

            do {
                let premiumOptions =
                    Self.premiumSnapshotOptions(
                        for: points,
                        size: snapshotSize
                    )

                snapshot =
                    try await MKMapSnapshotter(
                        options: premiumOptions
                    )
                    .start()
            } catch {
                // Device/MapKit fallback: retain the current lightweight
                // 2D presentation rather than dropping the workout visual.
                let fallbackOptions =
                    Self.fallbackSnapshotOptions(
                        for: points,
                        size: snapshotSize
                    )

                snapshot =
                    try await MKMapSnapshotter(
                        options: fallbackOptions
                    )
                    .start()
            }

            guard !Task.isCancelled else {
                return nil
            }

            let format =
                UIGraphicsImageRendererFormat
                    .default()
            format.scale = 2
            format.opaque = true

            let renderer =
                UIGraphicsImageRenderer(
                    size: snapshotSize,
                    format: format
                )

            let rendered =
                renderer.image { context in
                    snapshot.image.draw(
                        in: CGRect(
                            origin: .zero,
                            size: snapshotSize
                        )
                    )

                    let bounds = CGRect(
                        origin: .zero,
                        size: snapshotSize
                    )

                    let overlayColors = [
                        UIColor(
                            red: 0.93,
                            green: 0.96,
                            blue: 0.91,
                            alpha: 0.18
                        ).cgColor,
                        UIColor(
                            red: 0.10,
                            green: 0.18,
                            blue: 0.17,
                            alpha: 0.10
                        ).cgColor
                    ] as CFArray

                    if let gradient =
                        CGGradient(
                            colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: overlayColors,
                            locations: [0, 1]
                        ) {
                        context.cgContext.drawLinearGradient(
                            gradient,
                            start: CGPoint(x: 0, y: 0),
                            end: CGPoint(
                                x: bounds.maxX,
                                y: bounds.maxY
                            ),
                            options: []
                        )
                    }

                    guard points.count >= 2
                    else {
                        if let point =
                            points.first {
                            let location =
                                snapshot.point(
                                    for: point
                                )
                            Self.drawEndpoint(
                                at: location,
                                fill:
                                    UIColor.systemGreen
                            )
                        }
                        return
                    }

                    let routePath =
                        UIBezierPath()
                    routePath.lineCapStyle =
                        .round
                    routePath.lineJoinStyle =
                        .round

                    for (
                        index,
                        coordinate
                    ) in points.enumerated() {
                        let point =
                            snapshot.point(
                                for: coordinate
                            )

                        if index == 0 {
                            routePath.move(
                                to: point
                            )
                        } else {
                            routePath.addLine(
                                to: point
                            )
                        }
                    }

                    // ATHLTH Route Ribbon: a layered, dimensional route
                    // treatment rendered into the cached snapshot. This keeps
                    // Activity Center scrolling light while giving every GPS
                    // run the same premium visual identity.
                    UIColor.black
                        .withAlphaComponent(0.18)
                        .setStroke()
                    routePath.lineWidth = 24
                    context.cgContext.saveGState()
                    context.cgContext.setShadow(
                        offset: CGSize(width: 0, height: 7),
                        blur: 10,
                        color: UIColor.black
                            .withAlphaComponent(0.26)
                            .cgColor
                    )
                    routePath.stroke()
                    context.cgContext.restoreGState()

                    UIColor.white
                        .withAlphaComponent(0.96)
                        .setStroke()
                    routePath.lineWidth = 18
                    routePath.stroke()

                    // Paint short route segments separately so the ribbon can
                    // move through a restrained ATHLTH performance gradient.
                    let ribbonPalette: [UIColor] = [
                        UIColor(red: 0.05, green: 0.62, blue: 0.49, alpha: 1),
                        UIColor(red: 0.19, green: 0.78, blue: 0.45, alpha: 1),
                        UIColor(red: 0.68, green: 0.86, blue: 0.27, alpha: 1),
                        UIColor(red: 0.96, green: 0.73, blue: 0.18, alpha: 1),
                        UIColor(red: 0.96, green: 0.45, blue: 0.12, alpha: 1)
                    ]

                    let renderedPoints =
                        points.map {
                            snapshot.point(for: $0)
                        }

                    if renderedPoints.count >= 2 {
                        for index in 1..<renderedPoints.count {
                            let progress =
                                CGFloat(index - 1) /
                                CGFloat(max(renderedPoints.count - 2, 1))
                            let scaled =
                                progress *
                                CGFloat(ribbonPalette.count - 1)
                            let lower =
                                min(
                                    Int(floor(scaled)),
                                    ribbonPalette.count - 1
                                )
                            let upper =
                                min(lower + 1, ribbonPalette.count - 1)
                            let mix = scaled - CGFloat(lower)

                            let color =
                                Self.interpolate(
                                    ribbonPalette[lower],
                                    ribbonPalette[upper],
                                    fraction: mix
                                )

                            let segment = UIBezierPath()
                            segment.move(to: renderedPoints[index - 1])
                            segment.addLine(to: renderedPoints[index])
                            segment.lineCapStyle = .round
                            segment.lineJoinStyle = .round
                            color.setStroke()
                            segment.lineWidth = 12
                            segment.stroke()
                        }
                    }

                    UIColor.white
                        .withAlphaComponent(0.34)
                        .setStroke()
                    routePath.lineWidth = 3
                    routePath.stroke()

                    if let highestPoint,
                       let highestAltitudeMeters,
                       highestAltitudeMeters.isFinite,
                       highestAltitudeMeters > 0 {
                        let highlightLocation =
                            snapshot.point(
                                for: highestPoint
                            )

                        Self.drawHighestPoint(
                            at: highlightLocation,
                            altitudeMeters:
                                highestAltitudeMeters,
                            bounds: bounds
                        )
                    }

                    if let first =
                        points.first {
                        Self.drawEndpoint(
                            at:
                                snapshot.point(
                                    for: first
                                ),
                            fill:
                                UIColor.systemGreen
                        )
                    }

                    if let last =
                        points.last {
                        Self.drawFinishEndpoint(
                            at:
                                snapshot.point(
                                    for: last
                                )
                        )
                    }
                }

            guard !Task.isCancelled else {
                return nil
            }

            cache.setObject(
                rendered,
                forKey: key,
                cost: Int(
                    rendered.size.width *
                    rendered.size.height *
                    rendered.scale *
                    rendered.scale *
                    4
                )
            )

            return rendered
        } catch {
            return nil
        }
    }

    private static func premiumSnapshotOptions(
        for points: [CLLocationCoordinate2D],
        size: CGSize
    ) -> MKMapSnapshotter.Options {
        let options = MKMapSnapshotter.Options()
        options.size = size
        options.scale = 2
        options.traitCollection =
            UITraitCollection(
                userInterfaceStyle: .light
            )

        let configuration =
            MKHybridMapConfiguration(
                elevationStyle: .realistic
            )
        configuration.showsTraffic = false
        // Keep Apple's geographic labels/terrain context. Workout-specific
        // callouts are drawn by ATHLTH on top of the snapshot.
        options.preferredConfiguration =
            configuration

        options.camera =
            premiumCamera(
                for: points
            )

        return options
    }

    private static func fallbackSnapshotOptions(
        for points: [CLLocationCoordinate2D],
        size: CGSize
    ) -> MKMapSnapshotter.Options {
        let options = MKMapSnapshotter.Options()
        options.region = region(for: points)
        options.size = size
        options.scale = 2

        let configuration =
            MKStandardMapConfiguration(
                elevationStyle: .flat
            )
        configuration.emphasisStyle = .muted
        configuration.pointOfInterestFilter =
            .excludingAll
        configuration.showsTraffic = false

        options.preferredConfiguration =
            configuration
        options.traitCollection =
            UITraitCollection(
                userInterfaceStyle: .light
            )

        return options
    }

    private static func premiumCamera(
        for points: [CLLocationCoordinate2D]
    ) -> MKMapCamera {
        let mapRect =
            mapRect(for: points)
        let center =
            MKMapPoint(
                x: mapRect.midX,
                y: mapRect.midY
            )
            .coordinate

        let metersPerPoint =
            MKMetersPerMapPointAtLatitude(
                center.latitude
            )
        let spanMeters =
            max(
                mapRect.size.width,
                mapRect.size.height
            ) * metersPerPoint

        let camera = MKMapCamera()
        camera.centerCoordinate = center
        camera.pitch = 58
        camera.heading =
            principalHeading(
                for: points
            )
        camera.altitude =
            min(
                max(
                    spanMeters * 1.72,
                    1_100
                ),
                65_000
            )

        return camera
    }

    private static func mapRect(
        for points: [CLLocationCoordinate2D]
    ) -> MKMapRect {
        guard let first = points.first else {
            return MKMapRect.world
        }

        var rect = MKMapRect(
            origin: MKMapPoint(first),
            size: MKMapSize(width: 0, height: 0)
        )

        for coordinate in points.dropFirst() {
            let point = MKMapPoint(coordinate)
            rect = rect.union(
                MKMapRect(
                    x: point.x,
                    y: point.y,
                    width: 0,
                    height: 0
                )
            )
        }

        let minimumDimension = 700.0
        let width = max(rect.size.width, minimumDimension)
        let height = max(rect.size.height, minimumDimension)
        let paddedWidth = width * 1.42
        let paddedHeight = height * 1.62

        return MKMapRect(
            x: rect.midX - (paddedWidth / 2),
            y: rect.midY - (paddedHeight / 2),
            width: paddedWidth,
            height: paddedHeight
        )
    }

    private static func principalHeading(
        for points: [CLLocationCoordinate2D]
    ) -> CLLocationDirection {
        guard points.count >= 2 else {
            return 18
        }

        let mapPoints =
            sampled(
                points,
                maximumCount: 80
            )
            .map { MKMapPoint($0) }

        let meanX =
            mapPoints.reduce(0.0) {
                $0 + $1.x
            } /
            Double(mapPoints.count)
        let meanY =
            mapPoints.reduce(0.0) {
                $0 + $1.y
            } /
            Double(mapPoints.count)

        var xx = 0.0
        var yy = 0.0
        var xy = 0.0

        for point in mapPoints {
            let dx = point.x - meanX
            let dy = point.y - meanY
            xx += dx * dx
            yy += dy * dy
            xy += dx * dy
        }

        let axisAngle =
            0.5 *
            atan2(
                2 * xy,
                xx - yy
            )

        let dx = cos(axisAngle)
        let dy = sin(axisAngle)
        var heading =
            atan2(
                dx,
                -dy
            ) *
            180 /
            .pi

        heading += 12

        while heading < 0 {
            heading += 360
        }
        while heading >= 360 {
            heading -= 360
        }

        return heading
    }

    private static func interpolate(
        _ from: UIColor,
        _ to: UIColor,
        fraction: CGFloat
    ) -> UIColor {
        let t = min(max(fraction, 0), 1)

        var fr: CGFloat = 0
        var fg: CGFloat = 0
        var fb: CGFloat = 0
        var fa: CGFloat = 0
        var tr: CGFloat = 0
        var tg: CGFloat = 0
        var tb: CGFloat = 0
        var ta: CGFloat = 0

        from.getRed(&fr, green: &fg, blue: &fb, alpha: &fa)
        to.getRed(&tr, green: &tg, blue: &tb, alpha: &ta)

        return UIColor(
            red: fr + ((tr - fr) * t),
            green: fg + ((tg - fg) * t),
            blue: fb + ((tb - fb) * t),
            alpha: fa + ((ta - fa) * t)
        )
    }

    private static func drawHighestPoint(
        at point: CGPoint,
        altitudeMeters: Double,
        bounds: CGRect
    ) {
        guard bounds.insetBy(dx: 10, dy: 10)
            .contains(point)
        else {
            return
        }

        let dotOuter =
            CGRect(
                x: point.x - 6,
                y: point.y - 6,
                width: 12,
                height: 12
            )
        UIColor.white.setFill()
        UIBezierPath(
            ovalIn: dotOuter
        )
        .fill()

        let dotInner =
            CGRect(
                x: point.x - 3.5,
                y: point.y - 3.5,
                width: 7,
                height: 7
            )
        UIColor(
            red: 0.96,
            green: 0.57,
            blue: 0.12,
            alpha: 1
        )
        .setFill()
        UIBezierPath(
            ovalIn: dotInner
        )
        .fill()

        let title = "Highest point"
        let value =
            "\(Int(altitudeMeters.rounded())) m"

        let paragraph =
            NSMutableParagraphStyle()
        paragraph.alignment = .left

        let titleAttributes:
            [NSAttributedString.Key: Any] = [
                .font:
                    UIFont.systemFont(
                        ofSize: 10,
                        weight: .semibold
                    ),
                .foregroundColor:
                    UIColor.white
                        .withAlphaComponent(0.88),
                .paragraphStyle: paragraph
            ]
        let valueAttributes:
            [NSAttributedString.Key: Any] = [
                .font:
                    UIFont.systemFont(
                        ofSize: 12,
                        weight: .bold
                    ),
                .foregroundColor:
                    UIColor.white,
                .paragraphStyle: paragraph
            ]

        let bubbleSize =
            CGSize(width: 82, height: 38)
        var origin =
            CGPoint(
                x: point.x + 10,
                y: point.y - 43
            )

        if origin.x + bubbleSize.width >
            bounds.maxX - 8 {
            origin.x =
                point.x -
                bubbleSize.width -
                10
        }
        origin.x =
            min(
                max(origin.x, bounds.minX + 8),
                bounds.maxX -
                    bubbleSize.width -
                    8
            )
        origin.y =
            min(
                max(origin.y, bounds.minY + 8),
                bounds.maxY -
                    bubbleSize.height -
                    8
            )

        let bubbleRect =
            CGRect(
                origin: origin,
                size: bubbleSize
            )

        UIColor.black
            .withAlphaComponent(0.58)
            .setFill()
        UIBezierPath(
            roundedRect: bubbleRect,
            cornerRadius: 11
        )
        .fill()

        (title as NSString).draw(
            in: CGRect(
                x: bubbleRect.minX + 9,
                y: bubbleRect.minY + 6,
                width: bubbleRect.width - 18,
                height: 13
            ),
            withAttributes:
                titleAttributes
        )
        (value as NSString).draw(
            in: CGRect(
                x: bubbleRect.minX + 9,
                y: bubbleRect.minY + 18,
                width: bubbleRect.width - 18,
                height: 16
            ),
            withAttributes:
                valueAttributes
        )
    }

    private static func drawFinishEndpoint(
        at point: CGPoint
    ) {
        let outer =
            CGRect(
                x: point.x - 9,
                y: point.y - 9,
                width: 18,
                height: 18
            )
        UIColor.white.setFill()
        UIBezierPath(
            ovalIn: outer
        )
        .fill()

        let middle =
            outer.insetBy(
                dx: 2,
                dy: 2
            )
        UIColor.black
            .withAlphaComponent(0.88)
            .setFill()
        UIBezierPath(
            ovalIn: middle
        )
        .fill()

        let tile: CGFloat = 4
        for row in 0..<2 {
            for column in 0..<2 {
                if (row + column).isMultiple(of: 2) {
                    let tileRect =
                        CGRect(
                            x:
                                point.x -
                                tile +
                                CGFloat(column) *
                                tile,
                            y:
                                point.y -
                                tile +
                                CGFloat(row) *
                                tile,
                            width: tile,
                            height: tile
                        )
                    UIColor.white.setFill()
                    UIBezierPath(
                        rect: tileRect
                    )
                    .fill()
                }
            }
        }
    }

    private static func drawEndpoint(
        at point: CGPoint,
        fill: UIColor
    ) {
        let outer =
            CGRect(
                x: point.x - 8,
                y: point.y - 8,
                width: 16,
                height: 16
            )
        UIColor.white.setFill()
        UIBezierPath(
            ovalIn: outer
        ).fill()

        let inner =
            CGRect(
                x: point.x - 4.5,
                y: point.y - 4.5,
                width: 9,
                height: 9
            )
        fill.setFill()
        UIBezierPath(
            ovalIn: inner
        ).fill()
    }

    private static func sampled(
        _ values: [CLLocationCoordinate2D],
        maximumCount: Int
    ) -> [CLLocationCoordinate2D] {
        guard values.count > maximumCount,
              maximumCount > 2
        else {
            return values
        }

        let lastIndex = values.count - 1
        let step =
            Double(lastIndex) /
            Double(maximumCount - 1)

        return (0..<maximumCount).map {
            index in
            values[
                min(
                    Int(
                        (
                            Double(index) *
                            step
                        )
                        .rounded()
                    ),
                    lastIndex
                )
            ]
        }
    }

    private static func region(
        for points: [CLLocationCoordinate2D]
    ) -> MKCoordinateRegion {
        guard let first = points.first else {
            return MKCoordinateRegion(
                center:
                    CLLocationCoordinate2D(
                        latitude: 63.4305,
                        longitude: 10.3951
                    ),
                span: MKCoordinateSpan(
                    latitudeDelta: 0.08,
                    longitudeDelta: 0.08
                )
            )
        }

        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude

        for point in points.dropFirst() {
            minLatitude =
                min(
                    minLatitude,
                    point.latitude
                )
            maxLatitude =
                max(
                    maxLatitude,
                    point.latitude
                )
            minLongitude =
                min(
                    minLongitude,
                    point.longitude
                )
            maxLongitude =
                max(
                    maxLongitude,
                    point.longitude
                )
        }

        let latitudeDelta =
            max(
                (
                    maxLatitude -
                    minLatitude
                ) * 1.58,
                0.009
            )
        let longitudeDelta =
            max(
                (
                    maxLongitude -
                    minLongitude
                ) * 1.62,
                0.009
            )

        return MKCoordinateRegion(
            center:
                CLLocationCoordinate2D(
                    latitude:
                        (
                            minLatitude +
                            maxLatitude
                        ) / 2,
                    longitude:
                        (
                            minLongitude +
                            maxLongitude
                        ) / 2 -
                        longitudeDelta * 0.075
                ),
            span: MKCoordinateSpan(
                latitudeDelta:
                    latitudeDelta,
                longitudeDelta:
                    longitudeDelta
            )
        )
    }
}

private extension View {
    func homeRouteGlassPill() -> some View {
        self
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Color.black.opacity(0.46),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        Color.white.opacity(0.18),
                        lineWidth: 0.7
                    )
            }
    }
}

struct WorkoutPublishView: View {
    let initialWorkoutID: UUID?
    var initialVisibility: ProfileVisibility? = nil

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var session: AppSessionStore

    @State private var selectedWorkoutID: UUID?
    @State private var selectedSportCategory: ATHLTHSportCategory?
    @State private var visibility: ProfileVisibility = .publicProfile
    @State private var caption = ""
    @State private var publishing = false
    @State private var selectedAlreadyPublished = false
    @State private var showingActivityPrivacyConsent = false
    @State private var activityPrivacyError: String?
    @State private var includeRoute = false
    @State private var hideRouteStartAndEnd = true
    @State private var sharingRoute: [CLLocation] = []
    @State private var loadingRoute = false
    @State private var successMessage: String?

    init(initialWorkoutID: UUID? = nil,
         initialVisibility: ProfileVisibility? = nil) {
        self.initialWorkoutID = initialWorkoutID
        self.initialVisibility = initialVisibility
    }

    private var workouts: [SocialPublishableWorkout] {
        let localStrengthItems =
            strength.workoutHistory
                .filter(\.isFinished)
                .map(
                    SocialPublishableWorkout.init
                )
        let localStrengthIDs =
            Set(
                localStrengthItems
                    .map(\.id)
            )

        let healthItems =
            health.workouts
                .map(
                    SocialPublishableWorkout.init
                )
                .filter {
                    !(
                        $0.activity ==
                            .strength &&
                        localStrengthIDs
                            .contains($0.id)
                    )
                }

        return Array(
            (
                healthItems +
                localStrengthItems
            )
            .sorted {
                $0.startDate >
                $1.startDate
            }
            .prefix(60)
        )
    }

    private var selectedWorkout: SocialPublishableWorkout? {
        guard let selectedWorkoutID else { return nil }
        return workouts.first { $0.id == selectedWorkoutID }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Workout") {
                    if workouts.isEmpty {
                        Text("No recent workouts are available to publish.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(workouts) { workout in
                            Button {
                                selectedWorkoutID = workout.id
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: workout.activity.icon)
                                        .font(.title3)
                                        .foregroundStyle(ATHLTHTheme.accent)
                                        .frame(width: 36)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(workout.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)

                                        Text(
                                            "\(workout.summaryText) · \(workout.startDate.formatted(date: .abbreviated, time: .shortened))"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                        Text(workout.source)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Image(
                                        systemName: selectedWorkoutID == workout.id
                                            ? "checkmark.circle.fill"
                                            : "circle"
                                    )
                                    .foregroundStyle(
                                        selectedWorkoutID == workout.id
                                            ? ATHLTHTheme.accent
                                            : .secondary
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let workout = selectedWorkout {
                    if workout.isSports {
                        Section(ATHLTHLocalization.choose(english: "Sport", norwegian: "Idrett")) {
                            Picker(ATHLTHLocalization.choose(english: "Category", norwegian: "Underkategori"), selection: $selectedSportCategory) {
                                Text(ATHLTHLocalization.choose(english: "General sports", norwegian: "Generell idrett")).tag(Optional<ATHLTHSportCategory>.none)
                                ForEach(ATHLTHSportCategory.allCases) { category in
                                    Text(category.title).tag(Optional(category))
                                }
                            }
                        }
                    }
                    let partners = social.acceptedTrainingPartnerNames(
                        for: workout.id
                    )

                    if !partners.isEmpty {
                        Section("Training Together") {
                            Label(
                                partners.joined(separator: ", "),
                                systemImage: "person.2.fill"
                            )
                            .foregroundStyle(ATHLTHTheme.accent)

                            Text("Only friends who accepted the training invite are attached to this post.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section(ATHLTHLocalization.choose(english: "Route privacy", norwegian: "Personvern for ruten")) {
                        Toggle(ATHLTHLocalization.choose(english: "Include route map", norwegian: "Ta med rutekart"), isOn: $includeRoute)
                            .disabled(loadingRoute || sharingRoute.count < 2)
                        Toggle("Hide route start & end", isOn: $hideRouteStartAndEnd)
                        Text(ATHLTHLocalization.choose(english: "Review this choice for each post. The first and last 250 m areas stay hidden when protection is on.", norwegian: "Se over valget for hvert innlegg. De første og siste 250 m er skjult når beskyttelsen er på."))
                            .font(.caption).foregroundStyle(.secondary)
                        if loadingRoute {
                            ProgressView(ATHLTHLocalization.choose(english: "Loading route…", norwegian: "Laster rute…"))
                        } else if includeRoute {
                            let preview = WorkoutRouteSharing.preview(sharingRoute, hideStartAndEnd: hideRouteStartAndEnd)
                            if preview.isEmpty {
                                Text(ATHLTHLocalization.choose(english: "A safe route preview is unavailable. The map will stay private.", norwegian: "En trygg forhåndsvisning er ikke tilgjengelig. Kartet forblir privat."))
                                    .font(.caption)
                            } else {
                                WorkoutRouteSharePreview(coordinates: preview)
                            }
                            if !hideRouteStartAndEnd {
                                Label(ATHLTHLocalization.choose(english: "The full route may reveal your home or workplace.", norwegian: "Hele ruten kan vise hvor du bor eller jobber."), systemImage: "exclamationmark.shield")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        } else {
                            Text(ATHLTHLocalization.choose(english: "The GPS route is not included in this post.", norwegian: "GPS-ruten er ikke med i innlegget."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Section(ATHLTHLocalization.choose(
                        english: "Privacy", norwegian: "Personvern"
                    )) {
                        Label(ATHLTHLocalization.choose(
                            english: "HealthKit data, heart rate, zones and calories always stay private in the friends feed.",
                            norwegian: "Apple Helse-data, puls, pulssoner og kalorier er alltid private i vennefeeden."
                        ), systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Section("Post") {
                        TextField(
                            ATHLTHLocalization.choose(english: "Add a caption (optional)", norwegian: "Skriv en tekst (valgfritt)"),
                            text: $caption,
                            axis: .vertical
                        )
                        .lineLimit(2...5)

                        Picker("Who can see this", selection: $visibility) {
                            ForEach(ProfileVisibility.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }

                        if visibility != .privateOnly,
                           (social.privacy?.recentActivityVisibility == "private" ||
                            social.privacy?.shareRecentActivity == false) {
                            Label(ATHLTHLocalization.choose(
                                english: "Your profile hides shared activity, even if this post is public.",
                                norwegian: "Profilen skjuler delte aktiviteter selv om innlegget er offentlig."
                            ), systemImage: "eye.slash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Button(ATHLTHLocalization.choose(
                                english: "Allow friends to see my posts",
                                norwegian: "La venner se innleggene mine"
                            )) {
                                showingActivityPrivacyConsent = true
                            }
                        }
                        if let activityPrivacyError {
                            Text(activityPrivacyError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        if selectedAlreadyPublished {
                            Label(
                                "This workout is already published.",
                                systemImage: "checkmark.circle.fill"
                            )
                            .foregroundStyle(ATHLTHTheme.accent)
                        }
                    }
                }

                if let successMessage {
                    Section {
                        Label(successMessage, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(ATHLTHTheme.accent)
                    }
                }
            }
            .navigationTitle("Post Workout")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Allow friends to see shared workouts?",
                    norwegian: "Tillate at venner ser delte treningsøkter?"
                ),
                isPresented: $showingActivityPrivacyConsent,
                titleVisibility: .visible
            ) {
                Button(ATHLTHLocalization.choose(
                    english: "Enable for friends", norwegian: "Aktiver for venner"
                )) {
                    Task { await enableActivitySharingForFriends() }
                }
                Button(ATHLTHLocalization.choose(
                    english: "Keep private", norwegian: "Behold privat"
                ), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "This may also show older workouts that you previously shared. Fully private workouts remain private.",
                    norwegian: "Dette kan også vise eldre treningsøkter du tidligere har delt. Helt private økter forblir private."
                ))
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        selectedAlreadyPublished
                            ? "Update"
                            : "Publish"
                    ) {
                        Task { await publish() }
                    }
                    .disabled(
                        selectedWorkout == nil ||
                        publishing
                    )
                }
            }
            .task {
                visibility = initialVisibility ?? (settings.workoutSharingChoiceCompleted ? .friends : .privateOnly)

                if health.hasRequestedAuthorization && health.workouts.isEmpty {
                    await health.refreshAll()
                }

                if selectedWorkoutID == nil,
                   let initialWorkoutID,
                   workouts.contains(where: { $0.id == initialWorkoutID }) {
                    selectedWorkoutID = initialWorkoutID
                }
            }
            .task(id: selectedWorkoutID) {
                selectedSportCategory = selectedWorkoutID.flatMap {
                    ATHLTHSportCategory.load(userID: session.profile.userID)[$0.uuidString]
                }
                includeRoute = false
                sharingRoute = []
                loadingRoute = false
                // Publishing from a completed-result card starts with safe
                // map masking, even if a general default was changed.
                // The athlete can explicitly choose to reveal the full map.
                hideRouteStartAndEnd = initialVisibility != nil
                    ? true : settings.hideRouteStartAndEnd
                guard let selectedWorkoutID else {
                    selectedAlreadyPublished = false
                    caption = ""
                    visibility = initialVisibility ?? (settings.workoutSharingChoiceCompleted ? .friends : .privateOnly)
                    return
                }

                if let activity = await social.workoutActivity(
                    for: selectedWorkoutID
                ) {
                    selectedAlreadyPublished = true
                    if let raw = activity.metadata?["sport_category"], let category = ATHLTHSportCategory(rawValue: raw) {
                        selectedSportCategory = selectedSportCategory ?? category
                    }
                    caption = activity.metadata?["caption"] ?? ""
                    visibility =
                        ProfileVisibility(
                            rawValue: activity.visibility
                        ) ??
                        settings.defaultActivityVisibility
                } else {
                    selectedAlreadyPublished = false
                    caption = ""
                    visibility = initialVisibility ?? (settings.workoutSharingChoiceCompleted ? .friends : .privateOnly)
                }
                guard !Task.isCancelled, self.selectedWorkoutID == selectedWorkoutID,
                      let workout = selectedWorkout else { return }
                guard workout.isIndoor != true else { return }
                loadingRoute = true
                let detail = await health.workoutDetail(for: workout.id)
                guard !Task.isCancelled else { return }
                sharingRoute = detail.route
                loadingRoute = false
            }
        }
    }

    @MainActor
    private func enableActivitySharingForFriends() async {
        guard var updated = social.privacy else {
            activityPrivacyError = ATHLTHLocalization.choose(
                english: "Privacy settings could not be loaded.",
                norwegian: "Kunne ikke hente personverninnstillinger."
            )
            return
        }
        guard updated.profileVisibility != "private" else {
            activityPrivacyError = ATHLTHLocalization.choose(
                english: "Your profile is private. Change it in Social Privacy first.",
                norwegian: "Profilen din er privat. Endre dette under Sosialt personvern først."
            )
            return
        }
        updated.shareRecentActivity = true
        updated.recentActivityVisibility = "friends"
        switch await social.updatePrivacy(updated) {
        case .success:
            activityPrivacyError = nil
        case .failure:
            activityPrivacyError = ATHLTHLocalization.choose(
                english: "Could not update activity visibility.",
                norwegian: "Kunne ikke oppdatere aktivitetssynligheten."
            )
        }
    }

    private func publish() async {
        guard let workout = selectedWorkout else { return }

        let wasPublished = selectedAlreadyPublished
        publishing = true
        defer { publishing = false }

        let categorized = selectedSportCategory.map { workout.categorizedSport($0) } ?? workout
        let success = await social.publishWorkout(
            categorized,
            visibility: visibility,
            caption: caption,
            routePreview: includeRoute ? WorkoutRouteSharing.preview(sharingRoute, hideStartAndEnd: hideRouteStartAndEnd) : [],
            hideRouteStartAndEnd: hideRouteStartAndEnd,
            includeHealthData: false
        )

        if success {
            if workout.isSports, let selectedSportCategory {
                ATHLTHSportCategory.save(selectedSportCategory, workoutID: workout.id, userID: session.profile.userID)
            }
            selectedAlreadyPublished = true
            successMessage =
                wasPublished
                    ? ATHLTHLocalization.choose(english: "Workout updated in Activity.", norwegian: "Økten er oppdatert i Aktivitet.")
                    : ATHLTHLocalization.choose(english: "Workout published to Activity.", norwegian: "Økten er delt i Aktivitet.")

            try? await Task.sleep(for: .milliseconds(650))
            dismiss()
        }
    }
}
