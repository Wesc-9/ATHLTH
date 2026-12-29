import SwiftUI

/// Everything the first Train Together card asks about.
struct DirectTrainTogetherSetup: Equatable {
    var name: String
    var scheduledTime: Date
    var collaborative: Bool
    var rules: TrainTogetherRules
    var physical: Bool
    var indoor: Bool
    var meetingPoint: PlannedWorkoutMeetingPoint?
    var reminderMinutesBefore: Int
    /// My own choice, not a rule for the other athlete.
    var showsWeights: Bool
}

struct DirectTrainTogetherPartner: Equatable {
    let recipient: SocialProfileCard?
    let selectedID: UUID?
    let friends: [SocialProfileCard]
    let canChange: Bool
}

struct DirectTrainTogetherParticipants: View {
    let partner: DirectTrainTogetherPartner
    let onSelect: (UUID) -> Void
    @State private var showsFriends = false

    init(partner: DirectTrainTogetherPartner, onSelect: @escaping (UUID) -> Void) {
        self.partner = partner
        self.onSelect = onSelect
    }

    var body: some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere")) {
            VStack(alignment: .leading, spacing: 14) {
                ATHLTHMeParticipantRow()

                ATHLTHDirectParticipantRow(
                    recipient: partner.recipient,
                    fallbackTitle: ATHLTHLocalization.choose(
                        english: "Selected training partner", norwegian: "Valgt treningspartner"),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Direct training invitation · one recipient",
                        norwegian: "Direkte treningsinvitasjon · én mottaker"),
                    onChange: partner.canChange
                        ? { withAnimation(.easeInOut(duration: 0.2)) { showsFriends.toggle() } } : nil
                )

                if showsFriends && partner.canChange {
                    ATHLTHCompetitionFriendPicker(
                        friends: partner.friends,
                        recentRivals: [],
                        chosenIDs: partner.selectedID.map { [$0] } ?? [],
                        single: true,
                        limit: 1,
                        emptyText: ATHLTHLocalization.choose(
                            english: "Only people who follow you back can be invited to a workout.",
                            norwegian: "Kun personer dere følger gjensidig kan inviteres til en økt.")
                    ) { friend in
                        onSelect(friend.userID)
                        withAnimation(.easeInOut(duration: 0.2)) { showsFriends = false }
                    }
                }
            }
        }
    }
}

/// The first Train Together card: name, time, partner and how to train. It is
/// separate from the workout editor so that the editor's many stores cannot
/// redraw it while the athlete scrolls or types.
struct DirectTrainTogetherSetupContent: View, Equatable {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let incoming: DirectTrainTogetherSetup
    let partner: DirectTrainTogetherPartner
    let onSelectPartner: (UUID) -> Void
    let onEdit: (DirectTrainTogetherSetup) -> Void
    let onChooseMeetingPoint: () -> Void
    let onClose: () -> Void
    let onContinue: (DirectTrainTogetherSetup) -> Void
    /// Typing and choosing stay inside this card. The editor behind it only
    /// receives the finished value.
    @State private var draft: DirectTrainTogetherSetup
    @State private var rulesExpanded = false
    @State private var lastSent: DirectTrainTogetherSetup?

    init(incoming: DirectTrainTogetherSetup, partner: DirectTrainTogetherPartner,
         onSelectPartner: @escaping (UUID) -> Void,
         onEdit: @escaping (DirectTrainTogetherSetup) -> Void,
         onChooseMeetingPoint: @escaping () -> Void, onClose: @escaping () -> Void,
         onContinue: @escaping (DirectTrainTogetherSetup) -> Void) {
        self.incoming = incoming
        self.partner = partner
        self.onSelectPartner = onSelectPartner
        self.onEdit = onEdit
        self.onChooseMeetingPoint = onChooseMeetingPoint
        self.onClose = onClose
        self.onContinue = onContinue
        _draft = State(initialValue: incoming)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.incoming == rhs.incoming && lhs.partner == rhs.partner
    }

    var body: some View {
        Group {
            if ATHLTHDeviceRole.isIPad {
                GeometryReader { geometry in
                    if geometry.size.width >= 820 && !dynamicTypeSize.isAccessibilitySize {
                        wideSetup
                    } else {
                        compactSetup
                    }
                }
            } else {
                compactSetup
            }
        }
        .onChange(of: incoming) { _, updated in
            // The place picker, a restored draft or a new partner changes the
            // value from outside this card.
            if updated != lastSent && updated != draft { draft = updated }
        }
        .task(id: draft) {
            guard draft != incoming else { return }
            if draft.name != incoming.name {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            }
            send()
        }
        .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle("Tren sammen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Lukk") {
                    onClose()
                    dismiss()
                }
            }
        }
    }

    private func send() {
        lastSent = draft
        onEdit(draft)
    }

    @ViewBuilder
    private var setupCards: some View {
        Text("Avtal hvordan dere vil trene før dere setter sammen økten.")
            .font(.subheadline)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        ATHLTHSessionDetailsCard(name: $draft.name, scheduledTime: $draft.scheduledTime)
        DirectTrainTogetherParticipants(partner: partner, onSelect: onSelectPartner)
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "How it is built", norwegian: "Oppsett av økten")) {
            HStack(spacing: 8) {
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "Send a finished workout", norwegian: "Send ferdig økt"),
                                subtitle: ATHLTHLocalization.choose(english: "You set it up. Your friend approves.", norwegian: "Du setter opp. Vennen godkjenner."),
                                icon: "doc.text", selected: !draft.collaborative) {
                    draft.collaborative = false
                }
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "Build one together", norwegian: "Lag en sammen"),
                                subtitle: ATHLTHLocalization.choose(english: "You can both add and change exercises.", norwegian: "Begge kan legge til og endre øvelser."),
                                icon: "person.2", selected: draft.collaborative) {
                    draft.collaborative = true
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var executionCards: some View {
        ATHLTHSetupSection(title: ATHLTHLocalization.choose(english: "How you train", norwegian: "Gjennomføring")) {
            HStack(spacing: 8) {
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "In person", norwegian: "Fysisk sammen"),
                                subtitle: ATHLTHLocalization.choose(english: "You meet at the same place.", norwegian: "Dere møtes på samme sted."),
                                icon: "person.2.fill", selected: draft.physical) {
                    draft.physical = true
                }
                ATHLTHSetupTile(title: ATHLTHLocalization.choose(english: "Separately", norwegian: "Hver for dere"),
                                subtitle: ATHLTHLocalization.choose(english: "Same workout, different places.", norwegian: "Samme økt, hvert deres sted."),
                                icon: "network", selected: !draft.physical) {
                    draft.physical = false
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(ATHLTHLocalization.choose(english: "Training environment", norwegian: "Treningsmiljø"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.top, 2)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { environmentChoices }
            } else {
                HStack(spacing: 8) { environmentChoices }
                    .fixedSize(horizontal: false, vertical: true)
            }
            if draft.physical {
                Divider()
                meetingPlaceRows
            }
        }
        Toggle(isOn: $draft.showsWeights) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ATHLTHLocalization.choose(english: "Show my weights", norwegian: "Vis vekten min"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHLocalization.choose(
                    english: "Your friend sees your weights and reps while you train. You can turn it off at any time.",
                    norwegian: "Vennen ser vekt og reps mens du trener. Du kan slå det av når som helst."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .tint(ATHLTHPlanDesign.accentInk)
        .padding(16)
        .background { ATHLTHSetupStyle.cardBackground(radius: 20) }
        TrainTogetherRulesMenu(rules: draft.rules, expanded: $rulesExpanded) { draft.rules = $0 }
            .padding(16)
            .background { ATHLTHSetupStyle.cardBackground(radius: 20) }
            .id(Self.rulesID)
    }

    @ViewBuilder
    private var meetingPlaceRows: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Training place", norwegian: "Treningssted"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer(minLength: 4)
            if draft.meetingPoint != nil {
                Button(ATHLTHLocalization.choose(english: "Remove place", norwegian: "Fjern sted")) {
                    draft.meetingPoint = nil
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-direct-remove-training-place")
            }
        }
        Button {
            send()
            onChooseMeetingPoint()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.meetingPoint?.name ?? ATHLTHLocalization.choose(
                        english: "Address, gym, sports venue or hotel",
                        norwegian: "Adresse, treningssenter, idrettsanlegg eller hotell"
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    if let meetingPoint = draft.meetingPoint, meetingPoint.address != meetingPoint.name {
                        Text(meetingPoint.address)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-direct-training-place")
        if draft.meetingPoint != nil {
            TextField("Oppmøtebeskrivelse (valgfritt)", text: meetingInstructions, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...3)
                .padding(10)
                .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55),
                            in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var wideSetup: some View {
        HStack(alignment: .top, spacing: 24) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    setupCards
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityIdentifier("athlth-train-together-setup-left")

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        executionCards
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 18)
                }
                .scrollBounceBehavior(.basedOnSize)

                continueFooter
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityIdentifier("athlth-train-together-setup-right")
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .accessibilityIdentifier("athlth-train-together-wide-setup")
    }

    private static let rulesID = "athlth-train-together-rules"

    private var compactSetup: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    setupCards
                    executionCards
                }
                .padding(18)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: rulesExpanded) { _, expanded in
                guard expanded else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(Self.rulesID, anchor: .bottom)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            continueFooter
                .padding(.horizontal, 18)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
                .background {
                    // The cards fade out below the button instead of being cut.
                    LinearGradient(stops: [
                        .init(color: ATHLTHPlanDesign.warmCanvas.opacity(0), location: 0),
                        .init(color: ATHLTHPlanDesign.warmCanvas, location: 0.3)
                    ], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                }
        }
    }

    private var continueFooter: some View {
        VStack(spacing: 2) {
            TimelineView(.everyMinute) { _ in
                directTrainTogetherContinueButton
            }
            reminderLine
        }
        .padding(.top, 18)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
    }

    /// One quiet line below the button; the choices open in a menu.
    private var reminderLine: some View {
        let minutes = draft.reminderMinutesBefore
        return VStack(spacing: 0) {
            Menu {
                Picker(ATHLTHLocalization.choose(english: "Remind me", norwegian: "Påminn meg"),
                       selection: $draft.reminderMinutesBefore) {
                    ForEach(PlannedWorkoutReminderChoice.all, id: \.self) { choice in
                        Text(PlannedWorkoutReminderChoice.title(choice)).tag(choice)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: minutes > 0 ? "bell.fill" : "bell")
                    Text(ATHLTHLocalization.choose(english: "Remind me", norwegian: "Påminn meg") + ": " +
                         PlannedWorkoutReminderChoice.title(minutes))
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-direct-reminder")
            if PlannedWorkoutReminderChoice.isTooLate(minutes, start: draft.scheduledTime) {
                Text(ATHLTHLocalization.choose(
                    english: "The workout starts sooner than this. Choose a shorter reminder.",
                    norwegian: "Økten starter før dette. Velg et kortere varsel."))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 6)
            }
        }
    }


    private var meetingInstructions: Binding<String> {
        Binding(get: { draft.meetingPoint?.instructions ?? "" }, set: { value in
            draft.meetingPoint?.instructions = value.isEmpty ? nil : String(value.prefix(200))
        })
    }

    @ViewBuilder private var environmentChoices: some View {
        environmentTile(ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs"), icon: "sun.max", selected: !draft.indoor) {
            draft.indoor = false
        }
        environmentTile(ATHLTHLocalization.choose(english: "Indoors", norwegian: "Innendørs"), icon: "building.2", selected: draft.indoor) {
            draft.indoor = true
        }
    }

    private func environmentTile(_ title: String, icon: String,
                                 selected: Bool, action: @escaping () -> Void) -> some View {
        ATHLTHSetupTile(title: title, icon: icon, selected: selected, action: action)
    }

    private var directTrainTogetherContinueButton: some View {
        Button {
            guard draft.scheduledTime > Date() else { return }
            onContinue(draft)
        } label: {
            Label(ATHLTHLocalization.choose(english: "Choose the workout", norwegian: "Velg øktinnhold"), systemImage: "arrow.right")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(ATHLTHSetupStyle.midnightFill,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .opacity(draft.scheduledTime > Date() ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .disabled(draft.scheduledTime <= Date())
    }
}
