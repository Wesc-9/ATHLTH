import SwiftUI

private func workoutText(_ en: String, _ no: String) -> String {
    ATHLTHLocalization.choose(english: en, norwegian: no)
}

/// Observe already-loaded health history only while a Coach sheet is
/// presented. The ordinary workout studio and Home do not subscribe here.
struct ATHLTHCoachWorkoutEvidenceReader<Content: View>: View {
    @EnvironmentObject private var health: HealthKitManager
    let content: ([WorkoutSummary]) -> Content

    var body: some View {
        content(health.workouts)
    }
}

/// Sources refer to reviewed principles, not validation of an individual workout.
struct ATHLTHCoachEvidenceDisclosure: View {
    let ids: [String]
    var version: String? = nil

    var body: some View {
        let sources = ATHLTHUniversalCoachPolicy.references(ids: ids)
        if !sources.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text(workoutText("Relevant reviewed principles, not proof that this exact workout is optimal or safe for you.",
                                     "Relevante gjennomgåtte prinsipper, ikke bevis for at akkurat denne økten er optimal eller trygg for deg."))
                        .font(.caption)
                    ForEach(sources, id: \.id) { source in
                        if let url = URL(string: source.url) {
                            Link(destination: url) {
                                HStack(alignment: .top, spacing: 8) {
                                    Text(source.reference + " (\(source.year))")
                                        .font(.caption.weight(.medium))
                                    Spacer(minLength: 4)
                                    Image(systemName: "arrow.up.right").font(.caption2)
                                }
                            }
                        }
                    }
                    if let version {
                        Text(workoutText("Evidence register: ", "Forskningsregister: ") + version)
                            .font(.caption2)
                    }
                    Text(workoutText("Independent professional validation is pending.", "Uavhengig faglig validering gjenstår."))
                        .font(.caption2)
                }
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .padding(.top, 8)
            } label: {
                Label(workoutText("Research basis", "Forskningsgrunnlag"), systemImage: "book.closed")
                    .font(.caption.weight(.semibold))
            }
            .tint(ATHLTHPlanDesign.accentInk)
            .padding(10)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// One presentation for actual workout metadata and optional generated
/// selection reasoning, used by both guided and standalone proposal review.
struct ATHLTHCoachWorkoutRationale: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let blocks: [WorkoutTemplateBlock]
    let kind: WorkoutKind
    var reason: String? = nil

    var body: some View {
        DisclosureGroup(workoutText("Why this workout?", "Hvorfor denne økten?")) {
            VStack(alignment: .leading, spacing: 6) {
                if let reason, !reason.isEmpty { Text(reason) }
                Text(ATHLTHUniversalCoachPolicy.reviewExplanation(mode: ATHLTHCoachMode.classify(blocks: blocks, kind: kind)))
                if let method = blocks.compactMap(\.groupKind).first {
                    Text(workoutText("Method: ", "Treningsmetode: ") + method.title)
                }
                let muscles = Set(ATHLTHCoachScheduleVariety.muscleKeys(
                    blocks.filter { $0.resolvedPhase == .main })
                    .map { library.localizedBodyPartTitle(ExerciseLibraryStore.canonicalMuscleFilter($0)) })
                if !muscles.isEmpty {
                    Text(workoutText("Main muscles: ", "Hovedmuskler: ") + muscles.sorted().joined(separator: ", "))
                }
            }
            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline.weight(.medium)).tint(ATHLTHTrainDesign.bronze)
    }
}

struct ATHLTHCoachChatWorkoutIntakeCard: View {
    let intake: ATHLTHCoachChatWorkoutIntake
    let onChange: (ATHLTHCoachChatWorkoutIntake) -> Void
    let onGenerate: (ATHLTHCoachChatWorkoutIntake) -> Void
    var onGenerateWithCloud: ((ATHLTHCoachChatWorkoutIntake) -> Void)? = nil
    var onFindRoute: ((ATHLTHCoachChatWorkoutIntake) -> Void)? = nil
    @State private var confirmingCloud = false
    @State private var showingMore = false
    private func binding<T>(_ key: WritableKeyPath<ATHLTHCoachChatWorkoutIntake, T>) -> Binding<T> {
        Binding(get: { intake[keyPath: key] }, set: { value in
            var updated = intake
            updated[keyPath: key] = value
            onChange(updated)
        })
    }
    var body: some View {
        Group {
            if let setup = intake.cardioSetup {
                compactCardio(setup)
            } else {
                fullSetup
            }
        }
    }

    private func cardioBinding<T>(_ key: WritableKeyPath<ATHLTHCoachChatWorkoutIntake.CardioSetup, T>,
                                  fallback: T) -> Binding<T> {
        Binding(get: { intake.cardioSetup?[keyPath: key] ?? fallback }, set: { value in
            var updated = intake
            updated.cardioSetup?[keyPath: key] = value
            onChange(updated)
        })
    }

    private func compactCardio(_ setup: ATHLTHCoachChatWorkoutIntake.CardioSetup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: intake.focus == .walking ? "figure.walk" : "figure.run")
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                Text(intake.focus.title).font(.headline)
                Spacer()
                Text(setup.distanceKilometers.map { String(format: "%g km", $0) } ?? "\(intake.minutes) min")
                    .font(.subheadline.weight(.semibold))
            }
            Picker(workoutText("Setting", "Treningssted"), selection: Binding(
                get: { setup.setting }, set: { setting in
                    var updated = intake
                    updated.cardioSetup?.setting = setting
                    if let setting {
                        updated.place = setting == .outdoor ? .outdoors : .gym
                        if setting == .inclinedTreadmill {
                            updated.enduranceGoal = "easy"
                            updated.alternatives = 1
                        } else { updated.cardioSetup?.inclinePercent = nil }
                    }
                    onChange(updated)
                })) {
                Text(workoutText("Choose", "Velg")).tag(nil as ATHLTHCoachChatWorkoutIntake.CardioSetting?)
                ForEach(ATHLTHCoachChatWorkoutIntake.CardioSetting.allCases, id: \.self) { setting in
                    Text(setting.title).tag(Optional(setting))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("athlth-coach-cardio-setting")
            if setup.setting == .inclinedTreadmill {
                Stepper(workoutText("Incline", "Stigning") + ": " + (setup.inclinePercent.map { String(format: "%.1f %%", $0) } ?? "–"),
                    value: Binding(get: { setup.inclinePercent ?? 0 }, set: { value in
                        var updated = intake; updated.cardioSetup?.inclinePercent = value; onChange(updated)
                    }), in: 0...20, step: 0.5)
                if setup.inclinePercent == nil {
                    Button(workoutText("Confirm 0% incline", "Bekreft 0 % stigning")) {
                        var updated = intake; updated.cardioSetup?.inclinePercent = 0; onChange(updated)
                    }.font(.caption)
                }
                if setup.distanceKilometers != nil {
                    Button(workoutText("Use time instead of distance", "Bruk tid i stedet for distanse")) {
                        var updated = intake; updated.cardioSetup?.distanceKilometers = nil; onChange(updated)
                    }.font(.caption.weight(.medium))
                    Text(workoutText("Exact distance with incline is not supported yet.", "Distanse med stigning støttes ikke ennå."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if setup.setting == .outdoor, let onFindRoute {
                HStack {
                    Text(workoutText("Free running", "Fri økt")).font(.subheadline)
                    Spacer()
                    Button { onFindRoute(intake) } label: {
                        Label(workoutText("Find route", "Finn rute"), systemImage: "map")
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: 36)
                    }.buttonStyle(.bordered)
                }
            }
            Toggle(workoutText("Warm-up", "Oppvarming"), isOn: cardioBinding(\.warmup, fallback: true))
            Toggle(workoutText("Cooldown", "Avslutning"), isOn: cardioBinding(\.cooldown, fallback: true))
            DisclosureGroup(workoutText("More options", "Flere valg"), isExpanded: $showingMore) {
                VStack(alignment: .leading, spacing: 10) {
                    if let km = setup.distanceKilometers {
                        Stepper(String(format: "%g km", km), value: Binding(get: { km }, set: { value in
                            var updated = intake; updated.cardioSetup?.distanceKilometers = value; onChange(updated)
                        }), in: 0.5...50, step: 0.5)
                        Text(workoutText("Distance is for the main part; warm-up and cooldown are extra.", "Distansen gjelder hoveddelen; oppvarming og avslutning kommer i tillegg."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button(workoutText("Use time instead", "Bruk tid i stedet")) {
                            var updated = intake; updated.cardioSetup?.distanceKilometers = nil; onChange(updated)
                        }.font(.caption)
                    } else if intake.focus == .running && setup.setting != .inclinedTreadmill {
                        Button(workoutText("Set distance target", "Sett distansemål")) {
                            var updated = intake; updated.cardioSetup?.distanceKilometers = 5
                            updated.enduranceGoal = "easy"; updated.alternatives = 1; onChange(updated)
                        }.font(.caption)
                    }
                    Stepper(workoutText("Time budget", "Tidsramme") + ": \(intake.minutes) min",
                        value: binding(\.minutes), in: intake.durationRange, step: 5)
                    if setup.distanceKilometers == nil && setup.setting != .inclinedTreadmill {
                        Picker(workoutText("Purpose", "Formål"), selection: Binding(
                            get: { intake.enduranceGoal ?? "automatic" }, set: { value in
                                var updated = intake; updated.enduranceGoal = value == "automatic" ? nil : value; onChange(updated)
                            })) {
                            ForEach(ATHLTHUniversalCoachPolicy.EndurancePreference.choices(running: intake.focus == .running, outdoors: setup.setting == .outdoor)) { choice in
                                Text(choice.title).tag(choice.rawValue)
                            }
                        }
                        Stepper(workoutText("Alternatives", "Alternativer") + ": \(intake.alternatives)",
                            value: binding(\.alternatives), in: 1...3)
                    }
                    DatePicker(workoutText("Date", "Dato"), selection: binding(\.date),
                        in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    Picker(workoutText("Experience", "Erfaring"), selection: binding(\.experience)) {
                        ForEach(ATHLTHCoachChatPlanIntake.Experience.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle(workoutText("Train together", "Tren sammen"), isOn: Binding(
                        get: { intake.forTogether == true }, set: { value in var updated = intake; updated.forTogether = value; onChange(updated) }))
                    Toggle(workoutText("Remember these preferences", "Husk disse preferansene"), isOn: Binding(
                        get: { intake.rememberPreferences == true }, set: { value in var updated = intake; updated.rememberPreferences = value; onChange(updated) }))
                }.padding(.top, 6)
            }
            .font(.subheadline)
            Button { onGenerate(intake) } label: {
                Text(workoutText("Build workout", "Bygg økt"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ATHLTHPlanDesign.outgoingMessage, in: RoundedRectangle(cornerRadius: 13))
            }.buttonStyle(.plain)
            .disabled(setup.setting == nil ||
                (setup.setting == .inclinedTreadmill && (setup.inclinePercent == nil || setup.distanceKilometers != nil)))
            .opacity(setup.setting == nil ? 0.55 : 1)
        }
        .font(.subheadline)
        .tint(ATHLTHTrainDesign.bronze)
        .padding(12)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private var fullSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(workoutText("Workout setup", "Sett opp økt"), systemImage: "dumbbell").font(.headline)
            if let level = intake.recommendedDailyLevel, intake.isStrengthFocus {
                Text(level == .progression ? workoutText("Controlled progression", "Kontrollert progresjon") :
                    level == .normal ? workoutText("Normal effort", "Normal innsats") :
                    workoutText("Lighter effort", "Lettere innsats"))
                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            Picker(workoutText("Focus", "Fokus"), selection: Binding(get: { intake.focus }, set: { focus in
                var updated = intake
                updated.focus = focus
                updated.recommendedDailyLevel = nil
                updated.muscleGroups = nil
                updated.regionalFocus = nil
                updated.treadmillMinutes = nil
                updated.cardioSetup = nil
                if onFindRoute != nil { updated.prepareCardioSetup(from: "") }
                updated.minutes = min(updated.durationRange.upperBound, max(updated.durationRange.lowerBound, updated.minutes))
                onChange(updated)
            })) {
                ForEach(ATHLTHCoachChatWorkoutIntake.Focus.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if (intake.focus == .running || intake.focus == .walking) &&
                intake.cardioSetup?.distanceKilometers == nil && intake.cardioSetup?.setting != .inclinedTreadmill {
                Picker(workoutText("Workout purpose", "Øktformål"), selection: Binding(
                    get: { intake.enduranceGoal ?? "automatic" },
                    set: { value in var updated = intake; updated.enduranceGoal = value == "automatic" ? nil : value; onChange(updated) })) {
                    ForEach(ATHLTHUniversalCoachPolicy.EndurancePreference.choices(running: intake.focus == .running, outdoors: intake.place == .outdoors)) { choice in
                        Text(choice.title).tag(choice.rawValue)
                    }
                }
            }
            if intake.focus == .recovery {
                Picker(workoutText("Recovery goal", "Restitusjonsform"), selection: Binding(
                    get: { intake.recoveryGoal ?? "automatic" },
                    set: { value in var updated = intake; updated.recoveryGoal = value; updated.ownOnly = false; onChange(updated) })) {
                    Text(workoutText("Varied recovery", "Variert restitusjon")).tag("automatic")
                    Text(workoutText("Breathing and calm", "Pust og avspenning")).tag("calm")
                    Text(workoutText("Mobility", "Mobilitet")).tag("mobility")
                    Text(workoutText("After running", "Etter løping")).tag("post-run")
                    Text(workoutText("After leg day", "Etter beintrening")).tag("post-legs")
                    Text(workoutText("Upper body", "Overkropp")).tag("upper")
                    Text(workoutText("Self-massage", "Egenmassasje")).tag("massage")
                }
            }
            if intake.focus != .running && intake.focus != .walking && intake.focus != .recovery {
                Picker(workoutText("Goal", "Treningsmål"), selection: Binding(
                    get: { intake.strengthGoal ?? "general" },
                    set: { goal in var updated = intake; updated.strengthGoal = goal == "general" ? nil : goal; onChange(updated) })) {
                    Text(workoutText("Balanced strength", "Balansert styrke")).tag("general")
                    Text(workoutText("Muscle growth", "Muskelvekst")).tag("hypertrophy")
                    Text(workoutText("Maximal strength", "Maksimal styrke")).tag("maximal strength")
                }
            }
            if intake.focus == .fullBody {
                DisclosureGroup(workoutText("Muscle groups", "Muskelgrupper") + (intake.activeMuscleGroups.isEmpty ? "" : " · " + intake.workoutFocusTitle)) {
                    ForEach(ATHLTHCoachChatWorkoutIntake.MuscleGroup.allCases, id: \.self) { group in
                        Button {
                            var updated = intake
                            var groups = updated.muscleGroups ?? []
                            if groups.contains(group) { groups.remove(group) }
                            else if groups.count < 4 { groups.insert(group) }
                            updated.muscleGroups = groups
                            updated.regionalFocus = updated.regionalFocus?.filter { groups.contains($0.group) }
                            updated.method = .traditional
                            onChange(updated)
                        } label: {
                            HStack {
                                Text(group.title)
                                Spacer()
                                Image(systemName: intake.activeMuscleGroups.contains(group) ? "checkmark.circle.fill" : "circle")
                            }.frame(minHeight: 32)
                        }.buttonStyle(.plain)
                    }
                }.tint(ATHLTHTrainDesign.bronze)
                if !intake.activeMuscleGroups.isEmpty {
                    DisclosureGroup(workoutText("Muscle emphasis", "Mer presist muskelfokus")) {
                        ForEach(ATHLTHCoachChatWorkoutIntake.Region.allCases.filter { intake.activeMuscleGroups.contains($0.group) }, id: \.self) { region in
                            Button {
                                var updated = intake
                                var selected = updated.regionalFocus ?? []
                                if selected.contains(region) { selected.remove(region) }
                                else if selected.count < 3 { selected.insert(region) }
                                updated.regionalFocus = selected
                                onChange(updated)
                            } label: {
                                HStack {
                                    Text(region.title)
                                    Spacer()
                                    Image(systemName: intake.activeRegions.contains(region) ? "checkmark.circle.fill" : "circle")
                                }.frame(minHeight: 32)
                            }.buttonStyle(.plain)
                        }
                    }.tint(ATHLTHTrainDesign.bronze)
                }
            }
            if intake.hasExerciseConstraints {
                VStack(alignment: .leading, spacing: 6) {
                    Text(workoutText("Exercise requirements", "Øvelsesønsker")).font(.subheadline.weight(.semibold))
                    ForEach(Array((intake.requiredExerciseNames ?? []).enumerated()), id: \.offset) { index, name in
                        HStack {
                            Label(name, systemImage: "plus.circle")
                            Spacer()
                            Button { var updated = intake; updated.requiredExerciseNames?.remove(at: index); onChange(updated) } label: {
                                Image(systemName: "xmark.circle")
                            }.buttonStyle(.plain)
                        }
                    }
                    ForEach(Array((intake.excludedExerciseNames ?? []).enumerated()), id: \.offset) { index, name in
                        HStack {
                            Label(name, systemImage: "minus.circle")
                            Spacer()
                            Button { var updated = intake; updated.excludedExerciseNames?.remove(at: index); onChange(updated) } label: {
                                Image(systemName: "xmark.circle")
                            }.buttonStyle(.plain)
                        }
                    }
                    if let retained = intake.retainedExerciseIDs, !retained.isEmpty {
                        HStack {
                            Text(workoutText("Keep the other exercises", "Behold øvrige øvelser") + " (\(retained.count))")
                            Spacer()
                            Button(workoutText("Clear", "Frigjør")) {
                                var updated = intake
                                updated.retainedExerciseIDs = nil
                                onChange(updated)
                            }.buttonStyle(.plain).foregroundStyle(ATHLTHTrainDesign.bronze)
                        }
                    }
                    Text(workoutText("Names must match a unique available library exercise.", "Navn må samsvare med én tilgjengelig bibliotekøvelse."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if intake.focus == .fullBody && intake.activeMuscleGroups.isEmpty {
                Picker(workoutText("Method", "Treningsmetode"), selection: Binding(
                    get: { intake.method ?? .traditional },
                    set: { method in var updated = intake; updated.method = method; onChange(updated) })) {
                    ForEach(ATHLTHCoachChatWorkoutIntake.Method.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            DatePicker(workoutText("Date", "Dato"), selection: binding(\.date), in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
            if let running = intake.treadmillMinutes {
                VStack(alignment: .leading, spacing: 6) {
                    Label(workoutText("Treadmill + strength", "Tredemølle + styrke"), systemImage: "figure.run")
                        .font(.subheadline.weight(.semibold))
                    Text("\(running) min + \(intake.minutes - running) min · \(intake.minutes) min")
                    Text(workoutText("Confirm that a treadmill is available. Cardio stays easy and may be shorter based on recorded experience.",
                        "Bekreft at du har tredemølle. Løpingen holdes rolig og kan bli kortere ut fra registrert erfaring."))
                        .font(.caption).foregroundStyle(.secondary)
                    Button(workoutText("Remove treadmill part", "Fjern mølledelen")) {
                        var updated = intake
                        updated.treadmillMinutes = nil
                        updated.minutes = max(15, intake.minutes - running)
                        onChange(updated)
                    }.buttonStyle(.plain).foregroundStyle(ATHLTHTrainDesign.bronze)
                }
            } else {
                Stepper(workoutText("Duration", "Varighet") + ": \(intake.minutes) min", value: binding(\.minutes), in: intake.durationRange, step: 5)
                if intake.cardioSetup?.distanceKilometers == nil && intake.cardioSetup?.setting != .inclinedTreadmill {
                    Stepper(workoutText("Alternatives", "Alternativer") + ": \(intake.alternatives)", value: binding(\.alternatives), in: 1...3)
                }
            }
            if intake.cardioSetup == nil {
                Picker(workoutText("Place", "Treningssted"), selection: binding(\.place)) {
                    ForEach([ATHLTHCoachChatPlanIntake.Place.gym, .home, .outdoors], id: \.self) { Text($0.title).tag($0) }
                }
            }
            Picker(workoutText("Experience", "Erfaring"), selection: binding(\.experience)) {
                ForEach(ATHLTHCoachChatPlanIntake.Experience.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle(workoutText("Train together", "Tren sammen"), isOn: Binding(
                get: { intake.forTogether == true },
                set: { value in var updated = intake; updated.forTogether = value; onChange(updated) }))
            if intake.forTogether == true {
                Text(workoutText("Choose a shared difficulty and equipment you both have. No partner health data is read.",
                    "Velg et nivå og utstyr som passer begge. Ingen helseopplysninger fra treningspartneren hentes."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if intake.focus != .recovery {
                Toggle(workoutText("Only my exercises", "Kun mine øvelser"), isOn: binding(\.ownOnly))
            }
            Toggle(workoutText("Remember these preferences", "Husk disse preferansene"), isOn: Binding(
                get: { intake.rememberPreferences == true },
                set: { value in var updated = intake; updated.rememberPreferences = value; onChange(updated) }))
                .font(.subheadline)
            Text(intake.focus == .recovery
                 ? workoutText("Uses guided exercises without equipment. Rest is also a valid choice.", "Bruker veiledede øvelser uten utstyr. Hvile er også et alternativ.")
                 : workoutText("The requested time is a target. The real exercise and recovery estimate is shown; shorter workouts are explained.", "Ønsket varighet er et mål. Øvelser og pauser beregnes faktisk; kortere økter forklares."))
                .font(.caption).foregroundStyle(.secondary)
            Button { onGenerate(intake) } label: {
                Text(workoutText("Build workout", "Bygg økt")).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(ATHLTHTrainDesign.bronze)
             .disabled((intake.treadmillMinutes != nil && (intake.place != .gym || intake.forTogether == true || !intake.isStrengthFocus)) ||
                       (intake.cardioSetup != nil && intake.cardioSetup?.setting == nil) ||
                       (intake.cardioSetup?.setting == .inclinedTreadmill && (intake.cardioSetup?.inclinePercent == nil || intake.cardioSetup?.distanceKilometers != nil)))
            if let onGenerateWithCloud, intake.cardioSetup == nil,
               ATHLTHIntelligenceRoutingPolicy.supportsCloudWorkoutSelection(intake),
               ATHLTHIntelligenceEngine.isCloudAvailable {
                Button { confirmingCloud = true } label: {
                    Label(workoutText("Compare with Apple PCC", "Sammenlign med Apple PCC"), systemImage: "cloud")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).tint(ATHLTHTrainDesign.bronze)
                .disabled(ATHLTHIntelligenceEngine.cloudQuotaStatus == .limitReached)
                .confirmationDialog(workoutText("Use Apple Private Cloud Compute?", "Bruke Apple Private Cloud Compute?"),
                    isPresented: $confirmingCloud, titleVisibility: .visible) {
                    Button(workoutText("Compare workout options", "Sammenlign øktalternativer")) {
                        onGenerateWithCloud(intake)
                    }
                    Button(workoutText("Cancel", "Avbryt"), role: .cancel) {}
                } message: {
                    Text(workoutText("Apple receives your selected goal, duration, experience and official exercise names for this request. No health history, private exercises or chat messages are sent. This draft does not use history-based personalization.",
                        "Apple mottar valgt mål, varighet, erfaring og offisielle øvelsesnavn for denne forespørselen. Ingen helsehistorikk, private øvelser eller chatmeldinger sendes. Dette utkastet bruker ikke historikkbasert tilpasning."))
                }
                if ATHLTHIntelligenceEngine.cloudQuotaStatus == .limitReached {
                    Text(workoutText("PCC daily limit reached. You can still build locally.", "PCC-dagskvoten er brukt opp. Du kan fortsatt bygge økten lokalt."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(14).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct ATHLTHCoachChatWorkoutCard: View {
    let draft: ATHLTHCoachChatWorkoutDraft
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: draft.workout.kind.systemImage).font(.title2).foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 42, height: 42)
                .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.used ? workoutText("SCHEDULED", "PLANLAGT") : workoutText("WORKOUT DRAFT", "ØKTFORSLAG"))
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(draft.workout.title).font(.headline)
                Text("\(draft.workout.durationMinutes ?? 0) min · " + draft.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary)
                if let durationDescription = draft.durationDescription {
                    Text(durationDescription).font(.caption2).foregroundStyle(ATHLTHTrainDesign.bronze)
                }
                Text(workoutText("Open workout", "Åpne økt")).font(.subheadline).foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(ATHLTHTrainDesign.bronze)
        }.padding(14).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct ATHLTHCoachChatWorkoutPreview: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    let draft: ATHLTHCoachChatWorkoutDraft
    let ownerID: UUID
    let onUsed: () -> Void
    @State private var date = Date()
    @State private var error: String?
    @State private var saving = false
    @State private var showingTogetherEditor = false
 
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(draft.workout.title).font(.system(.largeTitle, design: .serif))
                    Text("\(draft.workout.durationMinutes ?? 0) min").foregroundStyle(.secondary)
                    ATHLTHCoachWorkoutRationale(blocks: draft.workout.resolvedWorkoutBlocks, kind: draft.workout.kind, reason: draft.recipeReason)
                    ATHLTHCoachEvidenceDisclosure(ids: ATHLTHUniversalCoachPolicy.generalReferences(
                        mode: ATHLTHCoachMode.classify(blocks: draft.workout.resolvedWorkoutBlocks, kind: draft.workout.kind)))
                    if let durationDescription = draft.durationDescription {
                        Text(durationDescription).font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    if let estimate = draft.personalEstimateMinutes, estimate != draft.workout.durationMinutes,
                       CoachHistoryPermission.isEnabled(userID: ownerID) {
                        Label(workoutText("Based on your recorded training pace: about \(estimate) min",
                            "Basert på ditt registrerte treningstempo: ca. \(estimate) min"), systemImage: "clock.arrow.circlepath")
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    ATHLTHWorkoutCompactOutlineView(
                        blocks: ATHLTHUnifiedWorkout.editorBlocks(from: draft.workout),
                        isRunning: draft.workout.kind == .running || draft.workout.kind == .walking,
                        showsExerciseArtwork: true,
                        opensLibraryExerciseDetails: true,
                        showsPhaseLabels: true,
                        showsCoachWeightSuggestions: true,
                        keepsPreparationSeparate: false)
                    DatePicker(workoutText("Date and time", "Dato og klokkeslett"), selection: $date)
                    if let error { Text(error).foregroundStyle(.red).font(.caption) }
                    if !draft.used {
                        Button {
                            guard session.signedIn, session.profile.userID == ownerID,
                                  ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(draft.workout,
                                    library: exerciseLibrary.selectableExercises) else {
                                error = workoutText("A library exercise is unavailable.", "En bibliotekøvelse er ikke tilgjengelig.")
                                return
                            }
                            showingTogetherEditor = true
                        } label: {
                            Label(workoutText("Customize or train together", "Tilpass økten eller tren sammen"), systemImage: "slider.horizontal.3")
                                .font(.headline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(ATHLTHTrainDesign.bronze)
                    }
                    Button { apply() } label: {
                        Text(draft.used ? workoutText("Already scheduled", "Allerede planlagt") : workoutText("Schedule workout", "Planlegg økten"))
                            .font(.headline).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTrainDesign.bronze)
                        .disabled(draft.used || saving)
                }.padding(20).frame(maxWidth: 700).frame(maxWidth: .infinity)
            }.background(ATHLTHTrainDesign.canvas)
            .navigationTitle(workoutText("Workout draft", "Øktforslag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(workoutText("Close", "Lukk")) { dismiss() } } }
            .sheet(isPresented: $showingTogetherEditor) {
                if session.signedIn, session.profile.userID == ownerID {
                    SessionEditorView(standaloneDate: date, initialSourceWorkout: draft.workout)
                }
            }
            .onAppear {
                date = Calendar.current.isDateInToday(draft.date) ? Date() :
                    Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: draft.date) ?? draft.date
            }
        }
    }

    @MainActor private func apply() {
        guard !draft.used, !saving, session.signedIn, session.profile.userID == ownerID,
              Calendar.current.startOfDay(for: date) >= Calendar.current.startOfDay(for: Date()) else { return }
        saving = true
        defer { saving = false }
        var workout = draft.workout
        let library = exerciseLibrary.selectableExercises
        guard ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(workout, library: library),
              ATHLTHWorkoutExerciseBinding.bind(&workout, library: library).isReady,
              ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(workout, library: library) else {
            error = workoutText("A library exercise is no longer available. Generate a new draft.", "En bibliotekøvelse er ikke lenger tilgjengelig. Lag et nytt forslag.")
            return
        }
        workout.scheduledStart = date
        session.addStandalonePlannedSession(workout)
        onUsed()
        dismiss()
    }
}
