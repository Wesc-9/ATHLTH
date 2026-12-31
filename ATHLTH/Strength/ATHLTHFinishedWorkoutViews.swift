import SwiftUI

/// The recorded result that belongs to one planned workout.
struct ATHLTHRecordedPlanResult {
    let summary: SocialPublishableWorkout
    let strength: StrengthWorkoutLog?

    @MainActor
    static func find(
        _ workout: PlannedSession, planID: UUID?, session: AppSessionStore, health: HealthKitManager,
        phone: IPhoneWorkoutStore, strength: StrengthWorkoutStore
    ) -> ATHLTHRecordedPlanResult? {
        guard session.signedIn else { return nil }
        let owner = session.profile.userID
        if strength.recordingAccountID == owner,
           let log = strength.workoutHistory.filter({ $0.isFinished && $0.plannedSessionID == workout.id })
                .max(by: { $0.startedAt < $1.startedAt }) {
            return ATHLTHRecordedPlanResult(summary: SocialPublishableWorkout(strengthWorkout: log), strength: log)
        }
        if phone.recordingAccountID == owner,
           let log = phone.history.filter({ $0.end != nil && $0.plannedSessionID == workout.id })
                .max(by: { $0.start < $1.start }) {
            return ATHLTHRecordedPlanResult(summary: SocialPublishableWorkout(phoneWorkout: log), strength: nil)
        }
        if let resolvedPlanID = planID ?? session.activePlan?.id,
           let id = session.linkedHealthWorkoutID(planID: resolvedPlanID, sessionID: workout.id),
           let recorded = health.workouts.first(where: { $0.id == id }) {
            return ATHLTHRecordedPlanResult(summary: SocialPublishableWorkout(summary: recorded), strength: nil)
        }
        return nil
    }
}

private func tr(_ en: String, _ no: String) -> String {
    ATHLTHLocalization.choose(english: en, norwegian: no)
}

private func spent(_ seconds: TimeInterval) -> String {
    let value = Int(max(seconds, 0).rounded())
    if value < 60 { return tr("\(value) sec", "\(value) sek") }
    if value < 3600 { return String(format: "%d:%02d min", value / 60, value % 60) }
    let minutes = Int((Double(value) / 60).rounded())
    return tr("\(minutes / 60) h \(minutes % 60) min", "\(minutes / 60) t \(minutes % 60) min")
}

private func kilograms(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...1))) + " kg"
}

/// Replaces the plan on the page of a finished workout. The plan is shown
/// only while the recorded result has not arrived.
struct ATHLTHFinishedWorkoutContent<Plan: View>: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let workout: PlannedSession
    let planID: UUID?
    @ViewBuilder let plan: Plan

    var body: some View {
        if let found = ATHLTHRecordedPlanResult.find(
            workout, planID: planID, session: session, health: health, phone: phone, strength: strength) {
            ATHLTHFinishedWorkoutHeader(
                title: ATHLTHCalendarFinishedText.title(workout.title), result: found, plannedMinutes: workout.durationMinutes)
            if let log = found.strength {
                ATHLTHFinishedStrengthCards(log: log)
            }
        } else {
            plan
        }
    }
}

private struct ATHLTHFinishedWorkoutHeader: View {
    let title: String
    let result: ATHLTHRecordedPlanResult
    let plannedMinutes: Int?

    private struct Stat: Identifiable {
        let title: String
        let value: String
        var id: String { title }
    }

    private var stats: [Stat] {
        let summary = result.summary
        var list: [Stat] = []
        func add(_ title: String, _ value: String?) {
            if let value { list.append(Stat(title: title, value: value)) }
        }
        let pulse: (average: Double?, maximum: Double?)
        if let log = result.strength {
            let time = ATHLTHFinishedWorkoutTimeline(workout: log)
            add(tr("Total time", "Total tid"), spent(time.total))
            if time.work > 0 { add(tr("Training", "Trening"), spent(time.work)) }
            let pause = time.betweenSets + time.betweenExercises
            if pause > 0 { add(tr("Pauses", "Pauser"), spent(pause)) }
            add(tr("Sets", "Sett"), "\(log.totalCompletedSets)")
            if log.totalCompletedReps > 0 { add("Reps", "\(log.totalCompletedReps)") }
            if log.totalVolumeKilograms > 0 { add(tr("Volume", "Volum"), kilograms(log.totalVolumeKilograms)) }
            pulse = (log.healthMetrics.averageHeartRate, log.healthMetrics.maxHeartRate)
        } else {
            add(tr("Time", "Tid"), spent(summary.duration))
            if let meters = summary.distanceMeters, meters > 0 {
                add(tr("Distance", "Distanse"),
                    (meters / 1_000).formatted(.number.precision(.fractionLength(2))) + " km")
                if summary.duration > 0, meters >= 100 {
                    let pace = Int((summary.duration / (meters / 1_000)).rounded())
                    add(tr("Pace", "Tempo"), String(format: "%d:%02d /km", pace / 60, pace % 60))
                }
            }
            pulse = (summary.recordedAverageHeartRate, summary.recordedMaximumHeartRate)
        }
        if let value = pulse.average, value > 0 { add(tr("Average pulse", "Snittpuls"), "\(Int(value.rounded()))") }
        if let value = pulse.maximum, value > 0 { add(tr("Highest pulse", "Høyeste puls"), "\(Int(value.rounded()))") }
        let energy = result.strength?.healthMetrics.activeCalories ?? summary.activeEnergyKilocalories
        if let energy, energy > 0 { add(tr("Active calories", "Aktive kalorier"), "\(Int(energy.rounded())) kcal") }
        return list
    }

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Label(tr("Completed", "Fullført"), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(result.summary.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide)) + " · " +
                     result.summary.startDate.formatted(date: .omitted, time: .shortened) + "–" +
                     result.summary.endDate.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let plannedMinutes, plannedMinutes > 0 {
                    Text(tr("Planned: \(plannedMinutes) min", "Planlagt: \(plannedMinutes) min"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12, alignment: .topLeading)],
                      alignment: .leading, spacing: 14) {
                ForEach(stats) { stat in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stat.value)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(stat.title)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityIdentifier("athlth-finished-workout-header")
    }
}

/// Where the time went, and each exercise with its sets and pauses.
struct ATHLTHFinishedStrengthCards: View {
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let log: StrengthWorkoutLog
    @State private var previous: [UUID: String] = [:]

    private struct Part: Identifiable {
        let title: String
        let seconds: TimeInterval
        let color: Color
        var id: String { title }
    }

    private func parts(_ time: ATHLTHFinishedWorkoutTimeline) -> [Part] {
        let blue = ATHLTHTheme.primaryAction, grey = ATHLTHTrainDesign.secondary
        let all = [
            Part(title: tr("Before the first set", "Før første sett"), seconds: time.before, color: grey.opacity(0.45)),
            Part(title: tr("Training", "Trening"), seconds: time.work, color: blue),
            Part(title: tr("Pause between sets", "Pause mellom sett"), seconds: time.betweenSets, color: blue.opacity(0.5)),
            Part(title: tr("Between exercises", "Mellom øvelser"), seconds: time.betweenExercises, color: blue.opacity(0.25)),
            Part(title: tr("Sets without a clock", "Sett uten klokke"), seconds: time.unmeasured, color: grey.opacity(0.7)),
            Part(title: tr("After the last set", "Etter siste sett"), seconds: time.after, color: grey.opacity(0.25)),
        ]
        return all.filter { $0.seconds >= 1 }
    }

    private var skippedExercises: [String] {
        log.exercises.filter { exercise in !exercise.sets.contains(where: \.isCompleted) }.map(\.exercise.displayName)
    }

    var body: some View {
        let time = ATHLTHFinishedWorkoutTimeline(workout: log)
        if !time.blocks.isEmpty {
            timeCard(time)
            exerciseCard(time)
                .task(id: log.id) { await loadPrevious() }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(ATHLTHTrainDesign.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func timeCard(_ time: ATHLTHFinishedWorkoutTimeline) -> some View {
        let shares = parts(time)
        let sum = max(shares.reduce(0) { $0 + $1.seconds }, 1)
        return ATHLTHTrainTogetherSurface(spacing: 14) {
            title(tr("Where the time went", "Slik gikk tiden"))
            GeometryReader { area in
                HStack(spacing: 0) {
                    ForEach(shares) { part in
                        Rectangle()
                            .fill(part.color)
                            .frame(width: area.size.width * CGFloat(part.seconds / sum))
                    }
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            VStack(spacing: 9) {
                ForEach(shares) { part in
                    HStack(spacing: 9) {
                        Circle().fill(part.color).frame(width: 9, height: 9)
                        Text(part.title).foregroundStyle(ATHLTHTrainDesign.ink)
                        Spacer(minLength: 8)
                        Text(spent(part.seconds))
                            .monospacedDigit()
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if time.paused >= 1 {
                    HStack(spacing: 9) {
                        Image(systemName: "pause.fill").font(.system(size: 9)).frame(width: 9)
                        Text(tr("Workout paused, not counted", "Økten satt på pause, ikke medregnet"))
                        Spacer(minLength: 8)
                        Text(spent(time.paused)).monospacedDigit()
                    }
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.subheadline)
            if time.after >= 600 {
                Text(tr("The workout kept running for \(spent(time.after)) after your last set.",
                        "Økten sto på i \(spent(time.after)) etter det siste settet ditt."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if time.unmeasured >= 1 {
                Text(tr("Sets finished without pressing Start set cannot be split into training and pause.",
                        "Sett som er fullført uten «Start sett», kan ikke deles i trening og pause."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func exerciseCard(_ time: ATHLTHFinishedWorkoutTimeline) -> some View {
        ATHLTHTrainTogetherSurface(spacing: 14) {
            title(tr("Exercises", "Øvelser"))
            ForEach(time.blocks) { block in
                if block.id == time.blocks.first?.id {
                    pauseRow(tr("Before the first set", "Før første sett"), time.before)
                } else {
                    pauseRow(tr("Pause before the next exercise", "Pause før neste øvelse"), block.pauseBefore)
                }
                blockView(block)
            }
            pauseRow(tr("After the last set", "Etter siste sett"), time.after)
            if !skippedExercises.isEmpty {
                Text(tr("Not done: ", "Ikke gjennomført: ") + skippedExercises.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("athlth-finished-workout-exercises")
    }

    @ViewBuilder
    private func pauseRow(_ title: String, _ seconds: TimeInterval) -> some View {
        if seconds >= 1 {
            HStack(spacing: 8) {
                Image(systemName: "pause.circle")
                Text(title)
                Spacer(minLength: 8)
                Text(spent(seconds)).monospacedDigit()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHTrainDesign.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private func blockView(_ block: ATHLTHFinishedWorkoutTimeline.Block) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 11) {
                artwork(block.exercises.first)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name(block))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(facts(block))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Text(spent(block.total))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .fixedSize()
            }
            .accessibilityElement(children: .combine)
            Text(split(block))
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(block.rows) { row in
                    setRow(row, grouped: block.style != nil)
                }
            }
            if block.exercises.count == 1, !block.isReturn, let exercise = block.exercises.first {
                if let last = previous[exercise.id] {
                    Text(tr("Last time: ", "Forrige gang: ") + last)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if exercise.auditedSkippedSets > 0 {
                    Text(tr("\(exercise.auditedSkippedSets) planned sets skipped",
                            "\(exercise.auditedSkippedSets) planlagte sett hoppet over"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }
        }
        .padding(13)
        .background(ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func name(_ block: ATHLTHFinishedWorkoutTimeline.Block) -> String {
        let names = block.style?.title ?? block.exercises.first?.exercise.displayName ?? ""
        return block.isReturn ? names + tr(" (continued)", " (fortsatt)") : names
    }

    private func facts(_ block: ATHLTHFinishedWorkoutTimeline.Block) -> String {
        var list = [block.start.formatted(date: .omitted, time: .shortened) + "–" +
                    block.end.formatted(date: .omitted, time: .shortened)]
        list.append(tr(block.rows.count == 1 ? "1 set" : "\(block.rows.count) sets", "\(block.rows.count) sett"))
        if block.reps > 0 { list.append("\(block.reps) reps") }
        if block.volume > 0 { list.append(kilograms(block.volume)) }
        return list.joined(separator: " · ")
    }

    private func split(_ block: ATHLTHFinishedWorkoutTimeline.Block) -> String {
        var list: [String] = []
        if block.work >= 1 { list.append(tr("Training ", "Trening ") + spent(block.work)) }
        if block.pause >= 1 { list.append(tr("Pause ", "Pause ") + spent(block.pause)) }
        if block.unmeasured >= 1 { list.append(tr("Without a clock ", "Uten klokke ") + spent(block.unmeasured)) }
        return list.joined(separator: " · ")
    }

    private func setRow(_ row: ATHLTHFinishedWorkoutTimeline.SetRow, grouped: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(row.set.setNumber)")
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .frame(width: 18, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    if grouped { Text(row.exerciseName).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary) }
                    Text(result(row.set)).foregroundStyle(ATHLTHTrainDesign.ink)
                }
                Spacer(minLength: 8)
                Text(row.work.map { spent($0) } ?? tr("no clock", "uten klokke"))
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            .font(.subheadline.monospacedDigit())
            if row.pauseAfter >= 1 {
                Text(tr("Pause ", "Pause ") + spent(row.pauseAfter))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .padding(.leading, 28)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    /// The result, with the plan beside it only where they differ.
    private func result(_ set: StrengthSetLog) -> String {
        var text = ATHLTHLiveExerciseOverview.setLine(set)
        if set.isWarmUp == true { text += tr(" · warm-up", " · oppvarming") }
        if let planned = set.plannedReps, let done = set.resolvedCompletedReps, planned != done,
           set.resolvedTargetKind == .reps {
            text += tr(" (planned \(planned))", " (plan \(planned))")
        }
        if let rpe = set.rpe, rpe > 0 { text += " · RPE " + rpe.formatted(.number.precision(.fractionLength(0...1))) }
        return text
    }

    private func artwork(_ exercise: StrengthExerciseLog?) -> some View {
        ZStack {
            ATHLTHPlanDesign.warmSurface
            AsyncImage(url: exercise?.exercise.imageURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Image(systemName: "dumbbell.fill").foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private func loadPrevious() async {
        let earlier = strength.workoutHistory.filter { $0.isFinished && $0.id != log.id && $0.startedAt < log.startedAt }
        var found: [UUID: String] = [:]
        for exercise in log.exercises {
            if Task.isCancelled { return }
            found[exercise.id] = ATHLTHLiveExerciseOverview.lastTime(exercise, history: earlier)
            await Task.yield()
        }
        previous = found
    }
}
