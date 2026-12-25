import SwiftUI

enum AthleteLoadSource {
    @MainActor static func assess(health: HealthKitManager, strength: StrengthWorkoutStore) -> AthleteLoadAssessment {
        let history = strength.workoutHistory.filter(\.isFinished)
        let linkedIDs = Set(history.compactMap { $0.healthMetrics.healthKitWorkoutUUID })
        var samples = health.workouts.filter { !linkedIDs.contains($0.id) }.map {
            AthleteLoadSample(date: $0.startDate, minutes: $0.duration / 60, effort: 4)
        }
        samples += history.map { workout in
            let effort = workout.exercises.flatMap(\.sets).filter(\.countsTowardTrainingLoad).compactMap { set -> Double? in
                if let rpe = set.rpe, rpe.isFinite { return min(10, max(1, rpe)) }
                if let rir = set.rir, rir.isFinite { return min(10, max(1, 10 - rir)) }
                return nil
            }
            return AthleteLoadSample(date: workout.startedAt, minutes: max(0, (workout.endedAt ?? workout.startedAt).timeIntervalSince(workout.startedAt)) / 60,
                effort: effort.isEmpty ? 4 : effort.reduce(0, +) / Double(effort.count))
        }
        return AthleteLoadEngine.assess(samples, recoveryScore: health.recovery.score)
    }
}
struct AthleteFuelView: View {
    @ObservedObject private var tools = AthleteToolsStore.shared

    private var voiceEnabled: Binding<Bool> {
        Binding(
            get: { tools.data.fuelVoiceEnabled == true },
            set: { tools.data.fuelVoiceEnabled = $0 }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: voiceEnabled) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Spoken reminders",
                            norwegian: "Talte påminnelser"
                        ),
                        systemImage: "waveform"
                    )
                }
                .tint(ATHLTHTheme.accentDeep)
                .disabled(
                    tools.data.fuel.carbohydrateGramsPerHour == 0 &&
                    tools.data.fuel.fluidMLPerHour == 0
                )
                if tools.data.fuel.carbohydrateGramsPerHour == 0 &&
                   tools.data.fuel.fluidMLPerHour == 0 {
                    Text(ATHLTHLocalization.choose(
                        english: "Choose a fluid or carbohydrate amount to enable voice reminders.",
                        norwegian: "Velg en mengde drikke eller karbohydrater før du aktiverer tale."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } footer: {
                Text(ATHLTHLocalization.choose(
                    english: "Audio Coach speaks during active workouts using your selected voice. No push notifications, calendar alarms or background reminders are created. Enable Audio Coach for the workout as well.",
                    norwegian: "Audio Coach snakker under aktive treningsøkter med den stemmen du har valgt. Ingen pushvarsler, alarmer eller bakgrunnsvarsler opprettes. Audio Coach må også være aktivert for økten."
                ))
            }

            Section(ATHLTHLocalization.choose(
                english: "Your voice plan",
                norwegian: "Din taleplan"
            )) {
                Stepper(
                    ATHLTHLocalization.choose(
                        english: "Plan length: \(tools.data.fuel.durationMinutes) min",
                        norwegian: "Planvarighet: \(tools.data.fuel.durationMinutes) min"
                    ),
                    value: $tools.data.fuel.durationMinutes,
                    in: 30...480,
                    step: 10
                )

                Stepper(
                    ATHLTHLocalization.choose(
                        english: "Speak every \(tools.data.fuel.intervalMinutes) min",
                        norwegian: "Snakk hvert \(tools.data.fuel.intervalMinutes). minutt"
                    ),
                    value: $tools.data.fuel.intervalMinutes,
                    in: 10...60,
                    step: 5
                )

                Stepper(
                    ATHLTHLocalization.choose(
                        english: "Carbohydrates: \(tools.data.fuel.carbohydrateGramsPerHour) g/hour",
                        norwegian: "Karbohydrater: \(tools.data.fuel.carbohydrateGramsPerHour) g/time"
                    ),
                    value: $tools.data.fuel.carbohydrateGramsPerHour,
                    in: 0...120,
                    step: 5
                )

                Stepper(
                    ATHLTHLocalization.choose(
                        english: "Fluids: \(tools.data.fuel.fluidMLPerHour) ml/hour",
                        norwegian: "Drikke: \(tools.data.fuel.fluidMLPerHour) ml/time"
                    ),
                    value: $tools.data.fuel.fluidMLPerHour,
                    in: 0...1500,
                    step: 50
                )

                LabeledContent(
                    ATHLTHLocalization.choose(
                        english: "Each spoken reminder",
                        norwegian: "Hver talepåminnelse"
                    ),
                    value: String(format: "%.0f g · %.0f ml",
                        tools.data.fuel.gramsPerReminder,
                        tools.data.fuel.fluidPerReminder)
                )
            }

            Section {
                Text(ATHLTHLocalization.choose(
                    english: "The plan follows elapsed workout time and never starts on its own. It stops when the workout ends and does not speak while paused. Amounts are your own configurable estimates, not personalized medical advice. Do not enable reminders with both amounts at zero.",
                    norwegian: "Planen følger økttiden og starter aldri på egen hånd. Den stopper når økten avsluttes og snakker ikke i pause. Mengdene er dine egne justerbare anslag, ikke personlige medisinske råd. Ikke aktiver med begge mengder satt til null."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Fuel & hydration",
            norwegian: "Energi og væske"
        ))
    }
}

struct AthleteGearMaintenanceView: View {
    @EnvironmentObject private var gear: ProfileGearStore
    @ObservedObject private var tools = AthleteToolsStore.shared
    var body: some View {
        List {
            if gear.items.isEmpty { Text(ATHLTHLocalization.choose(english: "Add gear to your profile to set maintenance intervals.", norwegian: "Legg til utstyr i profilen for å sette vedlikeholdsintervaller.")) }
            ForEach(gear.items) { item in
                NavigationLink(item.name) { AthleteGearRuleView(item: item) }
            }
        }.navigationTitle(ATHLTHLocalization.choose(english: "Gear maintenance", norwegian: "Vedlikehold av utstyr"))
    }
}
private struct AthleteGearRuleView: View {
    let item: ProfileGearItem
    @EnvironmentObject private var gear: ProfileGearStore
    @ObservedObject private var tools = AthleteToolsStore.shared
    @State private var interval = 500.0
    @State private var notifications = false
    @State private var note = ""
    private var km: Double { gear.usageStats(for: item).totalDistanceMeters / 1000 }
    var body: some View {
        Form {
            Section(ATHLTHLocalization.choose(english: "Maintenance interval", norwegian: "Vedlikeholdsintervall")) {
                LabeledContent(ATHLTHLocalization.choose(english: "Total registered use", norwegian: "Total registrert bruk"), value: String(format: "%.1f km", km))
                TextField(ATHLTHLocalization.choose(english: "Interval (km)", norwegian: "Intervall (km)"), value: $interval, format: .number).keyboardType(.decimalPad)
                Toggle(ATHLTHLocalization.choose(english: "Notify when service is due", norwegian: "Varsle når det er tid for service"), isOn: $notifications)
                Button(ATHLTHLocalization.choose(english: "Save interval", norwegian: "Lagre intervall")) {
                    Task {
                        let allowed = notifications ? await tools.requestNotifications() : true
                        guard allowed else { return }
                        let baseline = tools.data.gearRules[item.id]?.baselineKM ?? 0
                        tools.data.gearRules[item.id] = AthleteGearRule(intervalKM: interval, baselineKM: baseline, notifications: notifications)
                        await tools.checkGear(gear)
                    }
                }.disabled(!interval.isFinite || interval <= 0 || interval > 100_000)
                if let rule = tools.data.gearRules[item.id] {
                    Text(rule.remaining(at: km) <= 0 ? ATHLTHLocalization.choose(english: "Service is due", norwegian: "Det er tid for service") : String(format: "%.1f km until service", rule.remaining(at: km)))
                }
            }
            Section(ATHLTHLocalization.choose(english: "Record service", norwegian: "Registrer service")) {
                TextField(ATHLTHLocalization.choose(english: "Work performed", norwegian: "Utført arbeid"), text: $note)
                Button(ATHLTHLocalization.choose(english: "Record service at current mileage", norwegian: "Registrer service ved nåværende kilometer")) {
                    tools.data.services.append(AthleteGearService(gearID: item.id, date: Date(), odometerKM: km, note: String(note.prefix(1000))))
                    if var rule = tools.data.gearRules[item.id] { rule.baselineKM = km; rule.notified = false; tools.data.gearRules[item.id] = rule }
                    note = ""
                }
            }
            Section(ATHLTHLocalization.choose(english: "Service history", norwegian: "Servicehistorikk")) {
                ForEach(tools.data.services.filter { $0.gearID == item.id }.sorted { $0.date > $1.date }) { service in
                    Text("\(service.date.formatted(date: .abbreviated, time: .omitted)) · \(service.odometerKM, specifier: "%.1f") km\n\(service.note)")
                }
            }
        }.navigationTitle(item.name).task {
            interval = tools.data.gearRules[item.id]?.intervalKM ?? gear.detailRecords[item.id]?.replacementTargetKM ?? 500
            notifications = tools.data.gearRules[item.id]?.notifications ?? false
        }
    }
}

struct AthleteToolsRuntimeObserver: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var tools = AthleteToolsStore.shared
    var body: some View {
        Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            .task(id: session.signedIn ? session.profile.userID : nil) {
                await tools.switchAccount(session.signedIn ? session.profile.userID : nil)
                await refresh()
            }
            .onChange(of: gear.usageRecords) { _, _ in Task { await refresh() } }
            .onChange(of: health.workouts) { _, _ in Task { await refresh() } }
            .onChange(of: strength.workoutHistory) { _, _ in Task { await refresh() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refresh() } } }
    }
    private func refresh() async {
        guard session.signedIn, tools.userID == session.profile.userID else { return }
        await tools.checkGear(gear)
        await tools.checkLoad(AthleteLoadSource.assess(health: health, strength: strength))
    }
}
