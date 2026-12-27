import SwiftUI

/// Free strength records HealthKit metrics without inventing a prescription.
struct WatchFreeStrengthPage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @ScaledMetric(relativeTo: .largeTitle) private var timeFontSize = 35.0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "FREE STRENGTH", norwegian: "FRI STYRKEØKT"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WatchTheme.textPrimary)
                Label(workout.state == .paused
                      ? ATHLTHLocalization.choose(english: "Paused", norwegian: "Pause")
                      : ATHLTHLocalization.choose(english: "Active time", norwegian: "Aktiv tid"),
                      systemImage: workout.state == .paused ? "pause.circle" : "clock")
                    .font(.caption2)
                    .foregroundStyle(WatchTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(duration)
                    .font(.system(size: timeFontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WatchTheme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                    : AnyLayout(HStackLayout(spacing: 7))
                layout {
                    WatchStrengthReadout(
                        title: ATHLTHLocalization.choose(english: "PULSE", norwegian: "PULS"),
                        value: workout.hasFreshHeartRate && workout.heartRate.isFinite && workout.heartRate > 0
                            ? "\(Int(workout.heartRate.rounded()))" : "—",
                        symbol: "heart.fill"
                    )
                    WatchStrengthReadout(title: "KCAL",
                        value: workout.activeCalories.isFinite ? "\(Int(max(workout.activeCalories, 0).rounded()))" : "—",
                        symbol: "flame.fill")
                }
                WatchLiveStrengthExercisePickerButton()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("athlth-watch-simple-free-strength")
    }

    private var duration: String {
        let seconds = max(0, Int(workout.elapsedTime.isFinite ? workout.elapsedTime : 0))
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}


/// A compact, glanceable mode strip shared by the active set and status
/// pages. Uses absolute dates so Watch does not depend on iPhone timer ticks.
struct WatchStrengthModeStrip: View {
    let snapshot: WatchStrengthSessionSnapshot

    var body: some View {
        if let raw = snapshot.strengthModeRaw {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                HStack(spacing: 6) {
                    Text(modeName(raw))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(WatchTheme.accentDeep)
                    if raw == "dropset" {
                        Text(ATHLTHLocalization.choose(
                            english: "NO REST", norwegian: "UTEN PAUSE"
                        ))
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(WatchTheme.muted)
                    } else if raw == "emom" || raw == "amrap" {
                        Text(clock(at: timeline.date, raw: raw))
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(WatchTheme.textPrimary)
                    }
                    Spacer(minLength: 0)
                    if let round = snapshot.strengthModeRound,
                       let total = snapshot.strengthModeTotalRounds,
                       raw != "amrap", raw != "dropset" {
                        Text("\(round)/\(total)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(WatchTheme.muted)
                    }
                    if let station = snapshot.strengthModeStationIndex,
                       let total = snapshot.strengthModeStationCount,
                       total > 1 {
                        Text("\(station)/\(total)")
                            .font(.system(size: 8))
                            .foregroundStyle(WatchTheme.muted)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Training mode \(modeName(raw))",
                norwegian: "Treningsmodus \(modeName(raw))"
            ))
        }
    }

    private func modeName(_ raw: String) -> String {
        switch raw {
        case "emom": return "EMOM"
        case "amrap": return "AMRAP"
        case "dropset": return ATHLTHLocalization.choose(
            english: "DROP SET", norwegian: "DROPSETT"
        )
        case "circuit": return ATHLTHLocalization.choose(
            english: "CIRCUIT", norwegian: "SIRKEL"
        )
        case "superset": return ATHLTHLocalization.choose(
            english: "SUPERSET", norwegian: "SUPERSETT"
        )
        default: return ATHLTHLocalization.choose(
            english: "STRENGTH", norwegian: "STYRKE"
        )
        }
    }

    private func clock(at date: Date, raw: String) -> String {
        guard let started = snapshot.strengthModeStartedAt else { return "–" }
        let seconds = snapshot.strengthModeClockSeconds ??
            (raw == "emom" ? 60 : 720)
        let elapsed = max(0, date.timeIntervalSince(started))
        let remaining: TimeInterval
        if raw == "emom" {
            let slot = max(0, (snapshot.strengthModeRound ?? 1) - 1) *
                max(1, snapshot.strengthModeStationCount ?? 1) +
                max(0, (snapshot.strengthModeStationIndex ?? 1) - 1)
            remaining = max(0, Double(slot + 1) * seconds - elapsed)
        } else {
            remaining = max(0, seconds - elapsed)
        }
        let value = max(0, Int(ceil(remaining)))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

/// Lightweight, read-only pages around the existing strength set editor.
/// WatchWorkoutManager remains the sole owner of the workout and commands.
struct WatchStrengthSessionStatusPage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                WatchStrengthPageHeading(
                    title: ATHLTHLocalization.choose(
                        english: "WORKOUT STATUS",
                        norwegian: "ØKTSTATUS"
                    ),
                    symbol: "chart.bar.fill"
                )

                if let snapshot = workout.strengthSession {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(snapshot.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(snapshot.completedSets)")
                                .font(.system(size: 36, weight: .bold,
                                              design: .rounded))
                                .monospacedDigit()
                            Text("/ \(max(snapshot.totalSets, 1))")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(WatchTheme.muted)
                        }

                        Text(ATHLTHLocalization.choose(
                            english: "SETS COMPLETED",
                            norwegian: "SETT FULLFØRT"
                        ))
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(WatchTheme.accentDeep)

                        ProgressView(
                            value: Double(min(snapshot.completedSets,
                                              max(snapshot.totalSets, 1))),
                            total: Double(max(snapshot.totalSets, 1))
                        )
                        .tint(WatchTheme.liveAction)
                    }
                    .padding(11)
                    .watchSurface(radius: 18)

                    WatchStrengthModeStrip(snapshot: snapshot)
                    if snapshot.followsSharedExecutionOrder == true {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(ATHLTHLocalization.choose(english: "Shared order", norwegian: "Felles rekkefølge"), systemImage: "link")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(WatchTheme.accentDeep)
                            if let next = snapshot.nextExecutionLabel {
                                Text(next).font(.system(size: 12, weight: .medium)).lineLimit(2)
                            }
                            Text(ATHLTHLocalization.choose(english: "Managed on iPhone", norwegian: "Styres på iPhone"))
                                .font(.system(size: 9)).foregroundStyle(WatchTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9).watchSurface(radius: 14)
                    }

                    HStack(spacing: 7) {
                        WatchStrengthReadout(
                            title: ATHLTHLocalization.choose(
                                english: "TIME", norwegian: "TID"
                            ),
                            value: duration(workout.elapsedTime),
                            symbol: "clock.fill"
                        )
                        WatchStrengthReadout(
                            title: ATHLTHLocalization.choose(
                                english: "EXERCISES", norwegian: "ØVELSER"
                            ),
                            value: "\(min(snapshot.exerciseIndex + 1, snapshot.exerciseCount))/\(snapshot.exerciseCount)",
                            symbol: "dumbbell.fill"
                        )
                    }

                    if let name = snapshot.exerciseName {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ATHLTHLocalization.choose(
                                english: "CURRENT EXERCISE",
                                norwegian: "NÅVÆRENDE ØVELSE"
                            ))
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(WatchTheme.muted)
                            Text(name)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(2)
                            Text(ATHLTHLocalization.choose(
                                english: "Set \(min(snapshot.setIndex + 1, snapshot.setCount)) of \(snapshot.setCount)",
                                norwegian: "Sett \(min(snapshot.setIndex + 1, snapshot.setCount)) av \(snapshot.setCount)"
                            ))
                            .font(.system(size: 10))
                            .foregroundStyle(WatchTheme.muted)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .watchSurface(radius: 16)
                    }
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "Preparing workout details",
                        norwegian: "Klargjør øktdetaljer"
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(WatchTheme.muted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func duration(_ value: TimeInterval) -> String {
        let seconds = max(0, Int(value.isFinite ? value : 0))
        let hours = seconds / 3_600
        if hours > 0 {
            return String(format: "%d:%02d", hours, (seconds % 3_600) / 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct WatchStrengthExerciseQueuePage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                WatchStrengthPageHeading(
                    title: ATHLTHLocalization.choose(
                        english: "EXERCISE QUEUE",
                        norwegian: "ØVELSESOVERSIKT"
                    ),
                    symbol: "list.bullet"
                )

                WatchLiveStrengthExercisePickerButton()

                if let snapshot = workout.strengthSession,
                   let queue = snapshot.exerciseQueue,
                   !queue.isEmpty {
                    ForEach(queue.sorted(by: { $0.index < $1.index }),
                            id: \.index) { exercise in
                        queueRow(exercise, currentIndex: snapshot.exerciseIndex)
                    }
                } else if let snapshot = workout.strengthSession,
                          let name = snapshot.exerciseName {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(.system(size: 14, weight: .bold))
                        Text(ATHLTHLocalization.choose(
                            english: "Exercise \(snapshot.exerciseIndex + 1) of \(snapshot.exerciseCount)",
                            norwegian: "Øvelse \(snapshot.exerciseIndex + 1) av \(snapshot.exerciseCount)"
                        ))
                        .font(.system(size: 10))
                        .foregroundStyle(WatchTheme.muted)
                        Text(ATHLTHLocalization.choose(
                            english: "The full queue will appear after synchronization.",
                            norwegian: "Hele oversikten vises når den er synkronisert."
                        ))
                        .font(.system(size: 10))
                        .foregroundStyle(WatchTheme.muted)
                    }
                    .padding(11)
                    .watchSurface()
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "No exercises available yet.",
                        norwegian: "Ingen øvelser tilgjengelig ennå."
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(WatchTheme.muted)
                    .padding(11)
                    .watchSurface()
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func queueRow(
        _ exercise: WatchStrengthExerciseSummary,
        currentIndex: Int
    ) -> some View {
        let isCurrent = exercise.index == currentIndex
        let isComplete = exercise.isCompleted == true
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName:
                    isComplete ? "checkmark.circle.fill" :
                    isCurrent ? "circle.inset.filled" : "circle"
                )
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isCurrent || isComplete
                    ? WatchTheme.liveAction : WatchTheme.muted)

                Text("\(exercise.index + 1). \(exercise.name)")
                    .font(.system(size: 12, weight: isCurrent ? .bold : .semibold))
                    .lineLimit(2)

                Spacer(minLength: 1)

                Text("\(exercise.setCount)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchTheme.muted)
            }

            if let nextIndex = exercise.firstPendingSetIndex,
               let plan = exercise.setPlans?.first(where: {
                   $0.setNumber == nextIndex + 1
               }) {
                HStack(spacing: 5) {
                    if plan.isWarmUp == true {
                        Text(ATHLTHLocalization.choose(
                            english: "WARM-UP", norwegian: "OPPVARMING"
                        ))
                    }
                    if let reps = plan.reps {
                        Text("\(reps) reps")
                    } else if let seconds = plan.durationSeconds {
                        Text("\(seconds) s")
                    }
                    if exercise.isUnilateral == true {
                        Text(ATHLTHOneSidedExercise.perSideSuffix)
                    }
                    if let weight = plan.weightKilograms {
                        Text(String(format: "· %.1f kg", weight))
                    } else if let level = plan.resistanceLevel {
                        Text(ATHLTHLocalization.choose(
                            english: "· Level \(level)",
                            norwegian: "· Nivå \(level)"
                        ))
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(WatchTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            }

            if isCurrent {
                Text(ATHLTHLocalization.choose(
                    english: "CURRENT", norwegian: "AKTIV"
                ))
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(WatchTheme.liveAction)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchSurface(radius: 16)
    }
}

struct WatchStrengthPulsePage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                WatchStrengthPageHeading(
                    title: ATHLTHLocalization.choose(
                        english: "HEART RATE",
                        norwegian: "PULS"
                    ),
                    symbol: "heart.fill"
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(workout.heartRate > 0
                            ? "\(Int(workout.heartRate.rounded()))" : "—")
                            .font(.system(size: 52, weight: .bold,
                                          design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.65)
                        Text("bpm")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(WatchTheme.muted)
                    }
                    Text(workout.heartRate > 0
                        ? ATHLTHLocalization.choose(
                            english: "CURRENT", norwegian: "NÅVÆRENDE"
                          )
                        : ATHLTHLocalization.choose(
                            english: "WAITING FOR HEART RATE",
                            norwegian: "VENTER PÅ PULS"
                          ))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(WatchTheme.liveAction)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .watchSurface(radius: 18)

                HStack(spacing: 7) {
                    WatchStrengthReadout(
                        title: ATHLTHLocalization.choose(
                            english: "AVERAGE", norwegian: "SNITT"
                        ),
                        value: bpm(workout.averageHeartRate),
                        symbol: "heart.text.square"
                    )
                    WatchStrengthReadout(
                        title: ATHLTHLocalization.choose(
                            english: "MAX", norwegian: "MAKS"
                        ),
                        value: bpm(workout.maxHeartRate),
                        symbol: "heart.circle"
                    )
                }

                if let target = workout.targetAlertConfiguration,
                   target.heartRateEnabled {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ATHLTHLocalization.choose(
                            english: "TARGET ZONE",
                            norwegian: "MÅLSONE"
                        ))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(WatchTheme.accentDeep)

                        if let low = target.heartRateMinimumBPM,
                           let high = target.heartRateMaximumBPM {
                            Text("\(Int(low.rounded()))–\(Int(high.rounded())) bpm")
                                .font(.system(size: 15, weight: .bold,
                                              design: .rounded))
                                .monospacedDigit()
                        }

                        if let status = workout.liveTargetStatus {
                            Text(status)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(WatchTheme.muted)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .watchSurface()
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func bpm(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else { return "—" }
        return "\(Int(value.rounded()))"
    }
}

/// iPhone-only input mode must never show an action the Watch cannot commit.
struct WatchStrengthReadOnlySetPage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let snapshot = workout.strengthSession, snapshot.hasExercisePrescription {
                WatchStrengthPageHeading(
                    title: snapshot.isWarmUp == true
                        ? ATHLTHLocalization.choose(
                            english: "WARM-UP", norwegian: "OPPVARMING"
                          )
                        : ATHLTHLocalization.choose(
                            english: "CURRENT SET", norwegian: "AKTIVT SETT"
                          ),
                    symbol: "dumbbell.fill"
                )

                Text(snapshot.exerciseName ?? snapshot.title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .lineLimit(2)

                Text(ATHLTHLocalization.choose(
                    english: "Set \(snapshot.setIndex + 1) / \(snapshot.setCount)",
                    norwegian: "Sett \(snapshot.setIndex + 1) / \(snapshot.setCount)"
                ))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WatchTheme.muted)

                HStack(spacing: 7) {
                    WatchStrengthReadout(
                        title: (snapshot.targetKindRaw == "time"
                            ? ATHLTHLocalization.choose(
                                english: "TARGET", norwegian: "MÅL"
                              )
                            : "REPS") + (snapshot.isUnilateral == true ? "/SIDE" : ""),
                        value: snapshot.targetKindRaw == "time"
                            ? "\(snapshot.draftDurationSeconds ?? 0) s"
                            : "\(snapshot.draftReps)",
                        symbol: snapshot.targetKindRaw == "time"
                            ? "timer" : "repeat"
                    )
                    WatchStrengthReadout(
                        title: snapshot.barWeightKilograms == nil
                            ? ATHLTHLocalization.choose(
                                english: "LOAD", norwegian: "BELASTNING"
                            )
                            : ATHLTHLocalization.choose(
                                english: "TOTAL", norwegian: "TOTAL"
                            ),
                        value: snapshot.loadKindRaw == "resistanceLevel"
                            ? ATHLTHLocalization.choose(
                                english: "Level \(snapshot.draftResistanceLevel ?? 5)",
                                norwegian: "Nivå \(snapshot.draftResistanceLevel ?? 5)"
                              )
                            : String(format: "%.1f kg",
                                     snapshot.draftWeightKilograms),
                        symbol: "scalemass"
                    )
                }

                if snapshot.barWeightKilograms == nil,
                   snapshot.loadKindRaw != "resistanceLevel",
                   let basisLabel = ATHLTHWatchStrengthLoadBasisLabel.localized(
                       raw: snapshot.currentCoachLoadBasisRaw
                   ) {
                    Text(basisLabel)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(WatchTheme.muted)
                        .accessibilityIdentifier("watch-strength-load-basis")
                }

                if let bar = snapshot.barWeightKilograms {
                    Text(ATHLTHLocalization.choose(
                        english: "Bar \(bar.formatted()) kg · plates entered separately",
                        norwegian: "Stang \(bar.formatted()) kg · skiver legges inn separat"
                    ))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(WatchTheme.muted)
                }

                Label(
                    ATHLTHLocalization.choose(
                        english: "Log this set on iPhone",
                        norwegian: "Registrer settet på iPhone"
                    ),
                    systemImage: "iphone"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WatchTheme.accentDeep)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .watchSurface()
            } else {
                WatchFreeStrengthPage()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.top, 5)
    }
}

private struct WatchStrengthPageHeading: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(WatchTheme.liveAction)
            Text(title)
                .tracking(0.7)
                .foregroundStyle(WatchTheme.textPrimary)
        }
        .font(.system(size: 10, weight: .bold))
        .padding(.bottom, 2)
    }
}

private struct WatchStrengthReadout: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(WatchTheme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .foregroundStyle(WatchTheme.textPrimary)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchSurface(radius: 16)
    }
}

// Large one-column hit targets keep the live picker usable on smaller Watches.
private struct WatchLiveStrengthExercisePickerButton: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @State private var showingPicker = false

    var body: some View {
        if workout.offersStrengthExercisePicker {
            Button { showingPicker = true } label: {
                Label(ATHLTHLocalization.choose(english: "Add exercise", norwegian: "Legg til øvelse"),
                      systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("athlth-watch-live-add-exercise")
            .sheet(isPresented: $showingPicker) {
                WatchLiveStrengthExercisePicker()
                    .environmentObject(workout)
            }
        }
    }
}

private struct WatchLiveStrengthExercisePicker: View {
    private enum Sport: String, CaseIterable, Identifiable {
        case strength, running, walking, cycling, hiking, yoga, other
        var id: Self { self }
    }
    private enum Screen: Equatable {
        case types, strength, sports(Sport), interval(Sport), list
    }

    @EnvironmentObject private var workout: WatchWorkoutManager
    @State private var screen: Screen = .types
    @State private var returnFromList: Screen = .types
    @State private var filter: WatchStrengthExerciseFilter = .suggested
    @State private var offset = 0
    @State private var refresh = UUID()
    @State private var options: [WatchStrengthExercisePickerReply.Option] = []
    @State private var queuedExerciseIDs: Set<UUID> = []
    @State private var hasMore = false
    @State private var loading = false
    @State private var selecting = false
    @State private var unavailable = false
    @State private var feedback: String?

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Add exercise", "Legg til øvelse")).font(.headline).id("top")
                    if screen != .types {
                        pickerButton(tr("Back", "Tilbake"), symbol: "chevron.left", action: goBack)
                            .disabled(selecting)
                    }
                    screenContent
                }
                .padding(.horizontal, 7)
                .padding(.bottom, 8)
            }
            .onChange(of: screen) { _, _ in scroll.scrollTo("top", anchor: .top) }
            .onChange(of: offset) { _, _ in scroll.scrollTo("top", anchor: .top) }
        }
        .task(id: refresh) {
            guard screen == .list else { return }
            loading = true
            unavailable = false
            options = []
            hasMore = false
            feedback = nil
            let reply = await workout.requestStrengthExercisePicker(filter: filter, offset: offset)
            guard !Task.isCancelled, screen == .list else { return }
            defer { loading = false }
            guard let reply, reply.status == .options else { unavailable = true; return }
            options = reply.options
            hasMore = reply.hasMore
        }
    }

    @ViewBuilder
    private var screenContent: some View {
        switch screen {
        case .types:
            pickerButton(tr("Favorites", "Favoritter"), symbol: "star") { open(.favorites) }
            pickerButton(tr("Recently used", "Sist brukt"), symbol: "clock.arrow.circlepath") { open(.recent) }
            Text(tr("Training type", "Treningstype")).font(.footnote.weight(.semibold))
            ForEach(Sport.allCases) { sport in
                pickerButton(sportTitle(sport), symbol: sportIcon(sport)) {
                    screen = sport == .strength ? .strength : .sports(sport)
                }
            }
        case .strength:
            Text(tr("Strength", "Styrke")).font(.subheadline.weight(.semibold))
            ForEach([.suggested, .all] + WatchStrengthExerciseFilter.muscleFilters, id: \.rawValue) { option in
                pickerButton(filterTitle(option), symbol: "line.3.horizontal.decrease.circle") {
                    open(option, back: .strength)
                }
                .accessibilityAddTraits(option == filter ? .isSelected : [])
            }
        case .sports(let sport):
            Text(sportTitle(sport)).font(.subheadline.weight(.semibold))
            if sport == .running || sport == .walking {
                pickerButton(tr("Intervals", "Intervall"), symbol: "timer") { screen = .interval(sport) }
            } else {
                Text(tr("This activity cannot be added to an active strength workout from Watch.",
                        "Denne aktiviteten kan ikke legges til i en aktiv styrkeøkt fra klokken."))
                    .font(.footnote)
            }
        case .interval(let sport):
            Text(tr("Intervals", "Intervall")).font(.subheadline.weight(.semibold))
            if sport == .running {
                Text(tr("Use the live strength view on iPhone to add compatible treadmill intervals to this workout.",
                        "Bruk den aktive styrkevisningen på iPhone for å legge til kompatible mølleintervaller i denne økten."))
                    .font(.footnote)
            } else {
                Text(tr("A walking interval cannot be added to this active strength workout.",
                        "Et gåintervall kan ikke legges til i denne aktive styrkeøkten."))
                    .font(.footnote)
            }
        case .list:
            optionsSection
        }
    }

    @ViewBuilder
    private var optionsSection: some View {
        Text(filterTitle(filter)).font(.subheadline.weight(.semibold))
        if let feedback {
            Text(feedback)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WatchTheme.textPrimary)
        }
        if loading || selecting {
            ProgressView()
                .accessibilityLabel(tr("Waiting for iPhone", "Venter på iPhone"))
        } else if unavailable {
            Text(tr("Can't reach ATHLTH on iPhone for this workout.",
                    "Får ikke kontakt med ATHLTH på iPhone for denne økten."))
                .font(.footnote)
            pickerButton(tr("Try again", "Prøv igjen"), symbol: "arrow.clockwise") { refresh = UUID() }
        } else if options.isEmpty {
            Text(tr("Nothing here yet. Try strength suggestions.", "Ingenting her ennå. Prøv forslag under Styrke."))
                .font(.footnote)
        } else {
            Text(tr("Add to end of queue", "Legg sist i øvelseskøen"))
                .font(.footnote)
                .foregroundStyle(WatchTheme.textSecondary)
            ForEach(options) { option in
                pickerButton(option.title, symbol: queuedExerciseIDs.contains(option.id) ? "checkmark.circle" : "plus.circle") {
                    select(option)
                }
                .disabled(selecting || queuedExerciseIDs.contains(option.id))
            }
        }
        if !loading && !selecting {
            if hasMore {
                pickerButton(tr("Next page", "Neste side"), symbol: "arrow.right") {
                    changePage(by: WatchStrengthExercisePickerReply.maxOptions)
                }
            }
            if offset > 0 {
                pickerButton(tr("Previous page", "Forrige side"), symbol: "arrow.left") {
                    changePage(by: -WatchStrengthExercisePickerReply.maxOptions)
                }
            }
        }
    }

    private func open(_ filter: WatchStrengthExerciseFilter, back: Screen = .types) {
        self.filter = filter
        returnFromList = back
        offset = 0
        loading = true
        options = []
        hasMore = false
        feedback = nil
        screen = .list
        refresh = UUID()
    }

    private func goBack() {
        switch screen {
        case .types: break
        case .strength, .sports: screen = .types
        case .interval(let sport): screen = .sports(sport)
        case .list: screen = returnFromList
        }
        refresh = UUID()
    }

    private func changePage(by increment: Int) {
        offset = max(0, offset + increment)
        loading = true
        refresh = UUID()
    }

    private func select(_ option: WatchStrengthExercisePickerReply.Option) {
        guard !selecting else { return }
        selecting = true
        feedback = nil
        let chosenFilter = filter
        let chosenOffset = offset
        Task { @MainActor in
            let reply = await workout.requestStrengthExercisePicker(
                filter: chosenFilter, offset: chosenOffset, exerciseID: option.id
            )
            selecting = false
            if reply?.status == .queued {
                queuedExerciseIDs.insert(option.id)
                feedback = tr("Added: \(option.title)", "Lagt til: \(option.title)")
            } else if reply?.status == .unavailable {
                feedback = tr("Exercise couldn't be added. Reopen this list to refresh it.",
                              "Øvelsen kunne ikke legges til. Åpne listen på nytt for å oppdatere.")
            } else {
                feedback = tr("Not confirmed. Tap the same exercise again to check.",
                              "Ikke bekreftet. Trykk på samme øvelse igjen for å sjekke.")
            }
        }
    }

    private func pickerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
    }

    private func sportTitle(_ sport: Sport) -> String {
        switch sport {
        case .strength: return tr("Strength", "Styrke")
        case .running: return tr("Running", "Løping")
        case .walking: return tr("Walking", "Gåing")
        case .cycling: return tr("Cycling", "Sykling")
        case .hiking: return tr("Hiking", "Tur")
        case .yoga: return "Yoga"
        case .other: return tr("Other", "Annet")
        }
    }

    private func sportIcon(_ sport: Sport) -> String {
        switch sport {
        case .strength: return "dumbbell"
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .cycling: return "bicycle"
        case .hiking: return "figure.hiking"
        case .yoga: return "figure.mind.and.body"
        case .other: return "ellipsis"
        }
    }

    private func filterTitle(_ filter: WatchStrengthExerciseFilter) -> String {
        switch filter {
        case .suggested: return tr("Suggestions", "Forslag")
        case .all: return tr("All exercises", "Alle øvelser")
        case .recent: return tr("Recently used", "Sist brukt")
        case .favorites: return tr("Favorites", "Favoritter")
        case .chest: return tr("Chest", "Bryst")
        case .back: return tr("Back", "Rygg")
        case .shoulders: return tr("Shoulders", "Skuldre")
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .core: return tr("Core", "Kjerne")
        case .glutes: return tr("Glutes", "Sete")
        case .legs: return tr("Legs", "Bein")
        case .calves: return tr("Calves", "Legger")
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }
}
