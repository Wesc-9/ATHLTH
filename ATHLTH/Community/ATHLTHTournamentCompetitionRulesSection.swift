import SwiftUI

/// Premium advanced rules editor shared by personal and club tournaments.
/// The published values must also be validated by the server; this view never
/// awards points or grants permission by itself.
struct ATHLTHTournamentCompetitionRulesSection: View {
    @Binding var settings: ATHLTHTournamentCompetitionSettings
    var activities: Set<ATHLTHTournamentActivity> = []
    var showsStartTiming = true
    var isDuel = false
    var isSharedEvent = false
    var usesIndividualExerciseDeadlines = false
    @State private var showingMeetingPoint = false
    @State private var expandedAccess = false
    @State private var expandedAgreement = false
    @State private var expandedPrizes = false
    @State private var expandedFollowup = false
    @State private var expandedEnvironments = false
    @State private var datePickerReference = Date()

    private func activityVenuePicker(_ activity: ATHLTHTournamentActivity) -> some View {
        let options = settings.allowedEnvironments(activity: activity)
        let current = settings.activityEnvironments[activity.rawValue]
        return VStack(alignment: .leading, spacing: 3) {
            Label(activity.title, systemImage: activity.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
            Picker(activity.title, selection: Binding<ATHLTHCompetitionEnvironment?>(
                get: { settings.activityEnvironments[activity.rawValue] },
                set: { settings.activityEnvironments[activity.rawValue] = $0 }
            )) {
                Text("Samme som fellesregelen").tag(ATHLTHCompetitionEnvironment?.none)
                ForEach(ATHLTHCompetitionEnvironment.allCases.filter {
                    ($0 != settings.environment && options.contains($0)) || $0 == current
                }) { venue in
                    Text(venue.title).tag(Optional(venue))
                }
            }
            .pickerStyle(.menu)
            if let current, !options.contains(current) {
                Text("Velg en miljøregel som passer med fellesregelen.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Start og progresjon")
                    .font(.system(size: 21, weight: .regular, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                if showsStartTiming {
                Text("Hvordan starter konkurransen?")
                    .font(.subheadline.weight(.semibold))
                Picker("Startmåte", selection: $settings.startMode) {
                    ForEach(ATHLTHCompetitionStartMode.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.menu)
                if settings.startMode == .scheduled {
                    DatePicker(
                        "Dato og klokkeslett",
                        selection: Binding(
                            get: { settings.startsAt ??
                                datePickerReference.addingTimeInterval(86_400) },
                            set: { settings.startsAt = $0 }
                        ), in: datePickerReference...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .font(.subheadline)
                }
                Text("Alle deltakere må godta invitasjonen og trykke Klar. Ved valgt tidspunkt starter konkurransen så snart alle er klare og tidspunktet er nådd.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                Divider()
                }
                Toggle("Velg sluttdato", isOn: Binding(
                    get: { settings.endsAt != nil },
                    set: { enabled in
                        settings.endsAt = enabled ? max(Date(), settings.startsAt ?? Date()).addingTimeInterval(7 * 86_400) : nil
                    }))
                    .tint(ATHLTHArenaV3Style.gold)
                if settings.endsAt != nil {
                    DatePicker("Sluttdato og klokkeslett", selection: Binding(
                        get: { settings.endsAt ?? datePickerReference.addingTimeInterval(7 * 86_400) },
                        set: { settings.endsAt = $0 }),
                        in: max(datePickerReference, settings.startsAt ?? datePickerReference).addingTimeInterval(60)...,
                        displayedComponents: [.date, .hourAndMinute])
                        .font(.subheadline)
                    Text("Nye resultater kan ikke leveres etter sluttdatoen. Resultater levert innen fristen kan fortsatt godkjennes.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                } else {
                    Text("Avsluttes automatisk når alle resultater er avgjort.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Divider()
                if !isSharedEvent || usesIndividualExerciseDeadlines {
                Text("Når er øvelsene tilgjengelige?")
                    .font(.subheadline.weight(.semibold))
                Picker("Progresjon", selection: $settings.unlock) {
                    ForEach(ATHLTHCompetitionUnlock.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                .pickerStyle(.menu)
                if settings.unlock == .interval {
                    HStack(spacing: 10) {
                        Stepper(
                            ATHLTHLocalization.choose(english: "Every \(settings.every)", norwegian: "Hver \(settings.every)"),
                            value: $settings.every,
                            in: 1...settings.unit.maximumCount
                        )
                        Picker("Enhet", selection: $settings.unit) {
                            ForEach(ATHLTHCompetitionIntervalUnit.allCases) { unit in
                                Text(unit.title).tag(unit)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .font(.subheadline)
                } else if settings.unlock == .allAtStart {
                    Text("Alle øvelser i konkurransen eller oppgjøret åpner samtidig. Gjennomfør dem i valgfri rekkefølge, gjerne i samme treningsøkt. Hver øvelse må fortsatt ha sitt eget resultat.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                } else {
                    Text("Neste øvelse åpnes når alle deltakere har fullført, eller den forrige fristen er utløpt. Fraværende deltakere får 0.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                Divider()
                HStack(spacing: 12) {
                    Text("Gjennomføringsfrist")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("Frist", selection: $settings.completionHours) {
                        ForEach(ATHLTHTournamentCadence.completionHours,
                                id: \.self) { hours in
                            Text(ATHLTHTournamentCadence.window(hours))
                                .tag(hours)
                        }
                    }
                    .labelsHidden()
                    .tint(ATHLTHArenaV3Style.gold)
                }
                Label(
                    "Ikke gjennomført innen fristen: 0 poeng. Uavgjort ved to uteblivelser avgjøres ikke ved loddtrekning.",
                    systemImage: "clock.badge.exclamationmark"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                } else {
                    Text("Øvelsene gjennomføres i samme konkurranse. Resultatene sendes samlet til godkjenning.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())

            VStack(alignment: .leading, spacing: 12) {
                Text("Treningsmiljø og sted")
                    .font(.system(size: 21, weight: .regular, design: .serif))
                HStack(spacing: 8) {
                    Label("Treningsmiljø", systemImage: "location")
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Picker("Hvor er trening tillatt?", selection: $settings.environment) {
                        ForEach(ATHLTHCompetitionEnvironment.allCases.filter {
                            $0.supports(activities) || $0 == settings.environment
                        }) { venue in
                            Text(venue.title).tag(venue)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                Text(settings.environment.detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                if !settings.exerciseEnvironments.isEmpty {
                    HStack(spacing: 8) {
                        Text(ATHLTHLocalization.choose(english: "\(settings.exerciseEnvironments.count) separate exercise rules", norwegian: "\(settings.exerciseEnvironments.count) egne øvelsesregler"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        Spacer()
                        Button("Bruk fellesregelen") {
                            settings.exerciseEnvironments.removeAll()
                        }.font(.caption.weight(.medium))
                    }
                }
                if !settings.environment.supports(activities) || !settings.environment.supports(settings.race) {
                    Label("Treningsmiljøet passer ikke med valgte aktiviteter eller GPS-regler.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                if activities.count > 1 || !settings.activityEnvironments.isEmpty {
                    Divider()
                    DisclosureGroup("Egne miljøregler per treningsform", isExpanded: $expandedEnvironments) {
                        if expandedEnvironments {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Valgfritt. En egen regel kan bare begrense fellesregelen. Egne miljøkrav kan foreløpig bare lagres som mal.")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                                ForEach(ATHLTHTournamentActivity.allCases.filter { activities.contains($0) && $0.isAvailableForCreation }) { activity in
                                    activityVenuePicker(activity)
                                }
                                if !settings.activityEnvironments.isEmpty {
                                    Button("Bruk fellesregelen for alle") {
                                        settings.activityEnvironments.removeAll()
                                    }.font(.caption.weight(.medium))
                                }
                            }
                            .padding(.top, 10)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(ATHLTHArenaV3Style.gold)
                }
                if !settings.environmentsCanPublish(activities: activities) {
                    Text("Kan lagres som mal. Publisering av disse miljøkravene er sperret inntil serveren kan kontrollere dem.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Button {
                    showingMeetingPoint = true
                } label: {
                    Group {
                        if settings.hasMeetingPoint {
                            ATHLTHCompetitionMeetingPointPreview(settings: settings, editable: true)
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.and.ellipse")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Legg til møtepunkt (valgfritt)")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Søk i kart eller skriv adresse")
                                        .font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                        }
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())
            .fullScreenCover(isPresented: $showingMeetingPoint) {
                ATHLTHCompetitionMeetingPointPicker(settings: $settings)
            }

            VStack(alignment: .leading, spacing: 13) {
                Text("Svarfrist for invitasjoner")
                    .font(.system(size: 21, weight: .regular, design: .serif))
                Stepper(ATHLTHLocalization.choose(english: "Reply deadline: \(settings.invitationDays) days", norwegian: "Svarfrist: \(settings.invitationDays) dager"),
                        value: $settings.invitationDays, in: 1...30)
                    .font(.subheadline.weight(.semibold))
                Text("Standard er 3 dager. Invitasjoner som ikke besvares innen fristen, utløper automatisk.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                Divider()
                Text("Hvis noen ikke godtar eller svarer")
                    .font(.subheadline.weight(.semibold))
                if isDuel {
                    Text("Duellen avlyses hvis motstanderen ikke godtar invitasjonen.").font(.caption)
                } else {
                Picker("Ubesvarte invitasjoner",
                       selection: $settings.unansweredPolicy) {
                    ForEach(ATHLTHCompetitionUnansweredPolicy.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)
                Text(settings.unansweredPolicy == .replace
                    ? ATHLTHLocalization.choose(english: "The organizer gets an extra period of \(settings.invitationDays) days to find a replacement. If that fails, the competition is called off.", norwegian: "Arrangøren får en ekstra periode på \(settings.invitationDays) dager til å finne en erstatter. Hvis dette ikke lykkes, avlyses konkurransen.")
                    : settings.unansweredPolicy == .continue
                    ? ATHLTHLocalization.choose(english: "The competition can start with those who are ready, but a league needs at least 2 and a cup at least 4 participants.", norwegian: "Konkurransen kan starte med dem som er klare, men liga krever minst 2 og cup minst 4 deltakere.")
                    : ATHLTHLocalization.choose(english: "The competition is called off if an invitation expires without a reply.", norwegian: "Konkurransen avlyses hvis en invitasjon utløper uten svar."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                Divider()
                }
                Toggle("Kan publiseres i Feed etter avslutning",
                       isOn: $settings.allowFeedPost)
                    .tint(ATHLTHArenaV3Style.gold)
                    .font(.subheadline.weight(.medium))
                Text("På som standard. Arrangøren kan publisere først etter at konkurransen er fullført. Kun godkjente deltakere som har samtykket til reglene, nevnes i vennefeeden.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())

            if !isDuel {
            DisclosureGroup(
                "Invitasjoner og godkjenning",
                isExpanded: $expandedAccess
            ) {
                if expandedAccess {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Hvem kan invitere flere?")
                            .font(.subheadline.weight(.semibold))
                        Picker("Invitasjonsrett", selection: $settings.invitationPermission) {
                            ForEach(ATHLTHCompetitionInvitePermission.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                        Divider()
                        Text("Hvem godkjenner nye deltakere?")
                            .font(.subheadline.weight(.semibold))
                        Picker("Godkjenning", selection: $settings.joinApproval) {
                            ForEach(ATHLTHCompetitionJoinApproval.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                        Text("Den inviterte må alltid selv godta eller avslå. Andre kan ikke samtykke på vedkommendes vegne.")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    .padding(.top, 10)
                }
            }
            .font(.subheadline.weight(.semibold))
            .tint(ATHLTHArenaV3Style.gold)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())

            }
            DisclosureGroup(isExpanded: $expandedAgreement) {
                if expandedAgreement {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Legg til det dere ønsker å avtale utover konkurransereglene. Alle feltene er valgfrie.")
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        entry(ATHLTHLocalization.choose(english: "Allowed aids", norwegian: "Tillatte hjelpemidler"), text: $settings.agreement.allowed,
                              hint: ATHLTHLocalization.choose(english: "Equipment, surface or other clarifications", norwegian: "Utstyr, underlag eller andre avklaringer"))
                        entry(ATHLTHLocalization.choose(english: "Restrictions", norwegian: "Avgrensninger"), text: $settings.agreement.prohibited,
                              hint: ATHLTHLocalization.choose(english: "Any extra restrictions", norwegian: "Eventuelle ekstra begrensninger"))
                        Divider()
                        DisclosureGroup("Premier og utmerkelser", isExpanded: $expandedPrizes) {
                            VStack(alignment: .leading, spacing: 10) {
                                entry(ATHLTHLocalization.choose(english: "1st place", norwegian: "1. plass"), text: $settings.agreement.firstPrize, hint: ATHLTHLocalization.choose(english: "Optional", norwegian: "Valgfritt"))
                                entry(ATHLTHLocalization.choose(english: "2nd place", norwegian: "2. plass"), text: $settings.agreement.secondPrize, hint: ATHLTHLocalization.choose(english: "Optional", norwegian: "Valgfritt"))
                                if !isDuel || !settings.agreement.thirdPrize.isEmpty {
                                    entry(ATHLTHLocalization.choose(english: "3rd place", norwegian: "3. plass"), text: $settings.agreement.thirdPrize, hint: ATHLTHLocalization.choose(english: "Optional", norwegian: "Valgfritt"))
                                }
                            }.padding(.top, 8)
                        }
                        DisclosureGroup("Avtale etter konkurransen", isExpanded: $expandedFollowup) {
                            entry(ATHLTHLocalization.choose(english: "Optional follow-up", norwegian: "Frivillig oppfølging"), text: $settings.agreement.loserConsequence,
                                  hint: ATHLTHLocalization.choose(english: "E.g. plan the next group workout", norwegian: "F.eks. planlegge neste fellesøkt"))
                                .padding(.top, 8)
                        }
                        Text("Eventuelle tilleggsavtaler må være trygge, lovlige og godkjennes av alle før start. ATHLTH administrerer ikke premier eller oppfølging.")
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(.top, 10)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Tilleggsavtaler").font(.subheadline.weight(.semibold))
                        Text(settings.agreement.hasTerms ? ATHLTHLocalization.choose(english: "Agreements added", norwegian: "Avtaler lagt til") : ATHLTHLocalization.choose(english: "Optional · prizes and other agreements", norwegian: "Valgfritt · premier og øvrige avtaler"))
                            .font(.caption.weight(.regular))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .tint(ATHLTHArenaV3Style.gold)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())
        }
        .foregroundStyle(ATHLTHArenaV3Style.ink)
        .font(.subheadline)
        .tint(ATHLTHArenaV3Style.gold)
        .onAppear {
            expandedPrizes = !settings.agreement.firstPrize.isEmpty || !settings.agreement.secondPrize.isEmpty || !settings.agreement.thirdPrize.isEmpty
            expandedFollowup = !settings.agreement.loserConsequence.isEmpty
        }
        .onChange(of: settings.startMode) { _, value in
            if value == .scheduled && settings.startsAt == nil {
                settings.startsAt = Date().addingTimeInterval(86_400)
            }
            if value != .scheduled { settings.startsAt = nil }
        }
        .onChange(of: settings.startsAt) { _, start in
            if let end = settings.endsAt, let start, end <= start {
                settings.endsAt = start.addingTimeInterval(7 * 86_400)
            }
        }
        .onChange(of: settings.unit) { _, unit in
            settings.every = min(settings.every, unit.maximumCount)
        }
    }

    private func entry(
        _ title: String, text: Binding<String>, hint: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(hint, text: text, axis: .vertical)
                .lineLimit(1...3)
                .font(.subheadline.weight(.regular))
                .padding(11)
                .athlthWorkoutMovementSurface()
                .onChange(of: text.wrappedValue) { _, value in
                    if value.count > 500 {
                        text.wrappedValue = String(value.prefix(500))
                    }
                }
        }
    }
}
