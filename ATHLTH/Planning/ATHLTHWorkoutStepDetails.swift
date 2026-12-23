import SwiftUI

/// All values below come from the canonical workout block. This is not a
/// second recipe or a prose-only description of the session.
enum ATHLTHWorkoutStepTargetSummary {
    static func zoneLabel(for block: WorkoutTemplateBlock) -> String? {
        if let label = block.sourceIntensityZoneLabel,
           !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return label.replacingOccurrences(of: "-", with: "–")
        }
        if let zone = block.targetHeartRateZone, (1...5).contains(zone) {
            return "Z\(zone)"
        }
        return nil
    }

    static func percentRange(for block: WorkoutTemplateBlock) -> ClosedRange<Int>? {
        if let lower = block.targetHeartRatePercentMin,
           let upper = block.targetHeartRatePercentMax,
           lower.isFinite, upper.isFinite,
           (30...100).contains(lower), (30...100).contains(upper),
           lower <= upper {
            return Int(lower.rounded())...Int(upper.rounded())
        }
        if let zone = block.targetHeartRateZone, (1...5).contains(zone) {
            let boundaries = [50, 60, 70, 80, 90, 100]
            return boundaries[zone - 1]...boundaries[zone]
        }
        return nil
    }

    static func highlightedZones(for block: WorkoutTemplateBlock) -> Set<Int> {
        if let range = percentRange(for: block) {
            let boundaries = [50, 60, 70, 80, 90, 100]
            return Set((1...5).filter { zone in
                // Exclude mere boundary contact, e.g. Z1 at 60 is not Z2.
                range.lowerBound < boundaries[zone] &&
                    range.upperBound > boundaries[zone - 1]
            })
        }
        return block.targetHeartRateZone.map { [$0] }.map(Set.init) ?? []
    }

    static func hasHeartRateTarget(_ block: WorkoutTemplateBlock) -> Bool {
        !highlightedZones(for: block).isEmpty
    }

    static func phaseDescription(for block: WorkoutTemplateBlock) -> String {
        if block.resolvedPhase == .recovery || block.kind == .rest {
            return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Pause")
        }
        return block.resolvedPhase.title
    }
}

/// Read-only intensity guidance, distinct from executable athlete targets.
enum ATHLTHWorkoutIntensityOverview {
    static func lines(for blocks: [WorkoutTemplateBlock], title: String = "") -> [String] {
        let efforts = blocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery && $0.resolvedPhase == .main }
        let rests = blocks.filter(\.isRestOrActiveRecovery)
        let active = rests.filter(\.isActiveRecovery)
        func text(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
        func configured(_ steps: [WorkoutTemplateBlock]) -> String? {
            let ranges = steps.compactMap { ATHLTHWorkoutStepTargetSummary.percentRange(for: $0) }
            guard let lower = ranges.map(\.lowerBound).min(), let upper = ranges.map(\.upperBound).max() else { return nil }
            return "\(lower)–\(upper) % " + text("of max HR", "av makspuls") +
                (ranges.count < steps.count ? text(" (some steps)", " (enkelte deler)") : "")
        }
        var result: [String] = []
        let four = efforts.count == 4 && efforts.allSatisfy { abs(($0.durationSeconds ?? -1) - 240) < 2 } && (3...4).contains(rests.count)
        let short = efforts.count > 1 && efforts.allSatisfy { (1...90).contains($0.durationSeconds ?? 0) }
        let name = (title + " " + efforts.map(\.title).joined(separator: " ")).lowercased()
        if !efforts.isEmpty {
            let label = efforts.count > 1 ? text("Efforts", "Drag") : text("Intensity", "Intensitet")
            if let target = configured(efforts) {
                result.append(label + ": " + target + " · " + text("planned", "planlagt"))
            }
            let suggestion: String
            if four {
                suggestion = text("85–95% of max HR toward the end of the efforts.", "85–95 % av makspuls mot slutten av dragene.")
            } else if short {
                suggestion = text("Fast, repeatable pace · RPE 7–9/10 for hard intervals. Heart rate lags on short efforts.", "Rask, jevn fart · RPE 7–9/10 ved harde intervaller. Pulsen reagerer forsinket.")
            } else if name.contains("threshold") || name.contains("terskel") {
                suggestion = text("Controlled threshold effort; use your individual threshold.", "Kontrollert terskelintensitet – bruk din individuelle terskel.")
            } else if name.contains("easy") || name.contains("rolig") || name.contains("langtur") || name.contains("long run") || name.contains("recovery") || name.contains("restitusjon") || efforts.allSatisfy({ $0.cardioActivity == .walking }) {
                suggestion = text("Easy conversational effort when the goal is easy endurance.", "Rolig snakketempo når målet er rolig utholdenhet.")
            } else {
                suggestion = text("Follow the prescribed pace and intensity; keep repeated efforts consistent.", "Følg valgt tempo og intensitet. Hold gjentatte drag jevne.")
            }
            result.append(text("Guidance", "Veiledning") + ": " + suggestion)
        }
        if !active.isEmpty {
            if let target = configured(active) {
                result.append(text("Active recovery", "Aktiv pause") + ": " + target + " · " + text("planned", "planlagt"))
            }
            result.append(text("Recovery guidance", "Pauseveiledning") + ": " + (four
                ? text("Around 60–70% of max HR; easy jogging or walking.", "Ca. 60–70 % av makspuls – rolig jogg eller gange.")
                : text("Easy movement; regain control of breathing before the next effort.", "Rolig bevegelse – få kontroll på pusten før neste drag.")))
        }
        if rests.contains(where: { !$0.isActiveRecovery }) {
            result.append(text("Stationary recovery: rest as prescribed.", "Stillestående pause: hvil som angitt."))
        }
        if blocks.contains(where: { $0.kind == .exercise }) {
            result.append(text("Strength: follow sets, repetitions, load and any prescribed RIR. Prioritize controlled technique.", "Styrke: følg sett, repetisjoner, belastning og eventuell RIR. Prioriter kontrollert teknikk."))
        }
        if result.isEmpty && !blocks.isEmpty {
            result.append(text("Follow the prescribed duration and intensity for each activity.", "Følg planlagt varighet og intensitet for hver aktivitet."))
        }
        return result
    }
}

struct ATHLTHWorkoutIntensityOverviewView: View {
    let blocks: [WorkoutTemplateBlock]
    var title: String = ""

    var body: some View {
        let lines = ATHLTHWorkoutIntensityOverview.lines(for: blocks, title: title)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("athlth-workout-intensity-overview")
        }
    }
}

/// Concise instructions for an individual effort or recovery, based on the
/// real recipe order and exact exercise group. Never writes explanatory text
/// into the user's personal notes or changes the recording prescription.
enum ATHLTHWorkoutStepGuidance {
    struct Detail {
        let context: String
        let instructions: String
        let zone: String?
    }

    static func detail(
        for block: WorkoutTemplateBlock, in recipe: [WorkoutTemplateBlock]
    ) -> Detail {
        let source = block.groupID.flatMap { id in
            let matching = recipe.filter { $0.groupID == id }
            return matching.count >= 2 ? matching : nil
        } ?? (recipe.contains(where: { $0.editorDragID == block.editorDragID }) &&
              ATHLTHCompoundExerciseCatalog.fourByFourRecovery(recipe) != nil ? recipe : [block])
        let works = source.filter {
            $0.kind == .run && !$0.isRestOrActiveRecovery
        }
        let isRecovery = block.isRestOrActiveRecovery
        let isFourByFour = ATHLTHCompoundExerciseCatalog
            .fourByFourRecovery(source) != nil
        let isGroupedRun = works.count > 1 || block.groupKind == .intervals
        let isFourMinuteProtocol = isFourByFour || (
            works.count == 4 &&
            works.allSatisfy { abs(($0.durationSeconds ?? -1) - 240) < 2 } &&
            source.filter(\.isRestOrActiveRecovery).count >= 3
        )
        let shortEfforts = !works.isEmpty && works.allSatisfy {
            ($0.durationSeconds ?? 0) > 0 && ($0.durationSeconds ?? 0) <= 90
        }
        let distanceEfforts = !works.isEmpty && works.allSatisfy { ($0.distanceMeters ?? 0) > 0 }
        let isHill = works.contains {
            let title = $0.title.lowercased()
            return title.contains("hill") || title.contains("bakke")
        }
        let isNorwegian = ATHLTHLocalization.isNorwegian
        let time = block.durationSeconds.flatMap {
            $0.isFinite && $0 > 0 ? ATHLTHWorkoutStepCopy.duration($0) : nil
        }
        let configuredZone = ATHLTHWorkoutStepTargetSummary.zoneLabel(for: block)
            .map { isNorwegian
                ? $0.replacingOccurrences(of: "Z", with: "S") : $0
            }
        let zone = configuredZone ?? (
            isFourByFour && !isRecovery
                ? (isNorwegian ? "S4–S5" : "Z4–Z5")
                : nil
        )

        let ordinal: Int
        if isRecovery, let index = source.firstIndex(where: {
            $0.editorDragID == block.editorDragID
        }) {
            ordinal = source.prefix(through: index)
                .filter { $0.kind == .run && !$0.isRestOrActiveRecovery }.count
        } else {
            ordinal = (works.firstIndex(where: {
                $0.editorDragID == block.editorDragID
            }) ?? 0) + 1
        }

        let context: String
        if isGroupedRun {
            if isRecovery {
                context = ATHLTHLocalization.choose(
                    english: "Recovery after effort \(ordinal) of \(works.count)",
                    norwegian: "Pause etter drag \(ordinal) av \(works.count)"
                )
            } else if isFourByFour {
                context = ATHLTHLocalization.choose(
                    english: "Effort \(ordinal) of \(works.count) · 4×4 intervals",
                    norwegian: "Drag \(ordinal) av \(works.count) · 4×4 intervaller"
                )
            } else {
                context = ATHLTHLocalization.choose(
                    english: "Effort \(ordinal) of \(works.count)",
                    norwegian: "Drag \(ordinal) av \(works.count)"
                )
            }
        } else if isRecovery {
            context = block.isActiveRecovery
                ? ATHLTHLocalization.choose(
                    english: "Active recovery", norwegian: "Aktiv pause"
                )
                : ATHLTHLocalization.choose(
                    english: "Recovery", norwegian: "Pause"
                )
        } else {
            context = block.title
        }

        let instruction: String
        if isRecovery {
            if block.isActiveRecovery {
                let walking = block.cardioActivity == .walking
                let movement = ATHLTHLocalization.choose(
                    english: walking ? "Walk gently" : "Jog gently",
                    norwegian: walking ? "Gå rolig" : "Jogg rolig"
                )
                let finish = time.map {
                    ATHLTHLocalization.choose(english: " for " + $0, norwegian: " i " + $0)
                } ?? ""
                let base = movement + finish + ATHLTHLocalization.choose(
                    english: ". Reduce effort, relax your shoulders and regain control of your breathing. Follow the configured pace and heart-rate targets if present.",
                    norwegian: ". Senk belastningen, slapp av i skuldrene og få kontroll på pusten. Følg eventuelt valgt tempo og pulsmål."
                )
                let protocolTip: String
                if isFourMinuteProtocol {
                    protocolTip = ATHLTHLocalization.choose(
                        english: "In classic 4×4 training, active recovery usually lasts 2–4 minutes at around 60–70% of maximum heart rate. Easy jogging or walking can help you prepare for the next effort. The configured duration and targets take precedence.",
                        norwegian: "I klassisk 4×4 varer aktiv pause vanligvis 2–4 minutter ved omtrent 60–70 % av makspuls. Lett jogg eller gange hjelper deg å hente deg inn før neste drag. Valgt varighet og dine innstilte mål gjelder foran denne veiledningen."
                    )
                } else if isHill {
                    protocolTip = ATHLTHLocalization.choose(
                        english: "Recover with controlled movement on the descent where safe; do not run fast downhill just to meet a recovery pace.",
                        norwegian: "Hent deg inn med kontrollert bevegelse ned bakken der det er trygt. Ikke løp fort nedover bare for å treffe et pausetempo."
                    )
                } else if shortEfforts {
                    protocolTip = ATHLTHLocalization.choose(
                        english: "Short recoveries are not another hard effort. Ease off immediately and keep enough control to repeat the next effort at a similar speed. Heart rate may lag.",
                        norwegian: "Korte pauser er ikke nye harde drag. Senk farten med en gang, og behold nok overskudd til å gjenta neste drag med omtrent samme fart. Pulsen kan ligge etter."
                    )
                } else {
                    protocolTip = ATHLTHLocalization.choose(
                        english: "Keep recovery easy enough to repeat the next effort with good technique. Do not chase speed during the pause.",
                        norwegian: "Hold pausen så rolig at du kan gjennomføre neste drag med god teknikk. Ikke jag fart i pausen."
                    )
                }
                instruction = base + "\n\n" + protocolTip
            } else {
                instruction = ATHLTHLocalization.choose(
                    english: "Recover" + (time.map { " for \($0)" } ?? "") +
                        " before the next step. Use the time to regain control of your breathing.",
                    norwegian: "Ta pause" + (time.map { " i \($0)" } ?? "") +
                        " før neste drag. Bruk tiden til å roe ned pusten."
                )
            }
        } else if block.kind == .run && !isGroupedRun {
            let walking = block.cardioActivity == .walking
            let hasEndGoal = block.durationSeconds != nil || block.distanceMeters != nil
            instruction = hasEndGoal
                ? ATHLTHLocalization.choose(
                    english: walking ? "Walk to your chosen end goal." : "Run to your chosen end goal.",
                    norwegian: walking ? "Gå til valgt sluttmål." : "Løp til valgt sluttmål."
                )
                : ATHLTHLocalization.choose(
                    english: walking ? "Walk as long as you want." : "Run as long as you want.",
                    norwegian: walking ? "Gå så lenge du vil." : "Løp så lenge du vil."
                )
        } else if block.kind == .run {
            let base = ATHLTHLocalization.choose(
                english: (block.cardioActivity == .walking ? "Walk at a controlled effort" : "Run at a controlled, repeatable effort") +
                    (time.map { " for \($0)" } ?? "") +
                    ". Follow the configured pace and heart-rate targets if present.",
                norwegian: (block.cardioActivity == .walking ? "Gå med kontrollert innsats" : "Løp jevnt og kontrollert") +
                    (time.map { " i \($0)" } ?? "") +
                    ". Følg eventuelt valgt måltempo og pulssone."
            )
            let tip: String
            if isFourMinuteProtocol {
                tip = ATHLTHLocalization.choose(
                    english: "Classic 4×4 uses four four-minute efforts, typically around 85–95% of maximum heart rate. Start controlled, build intensity gradually and maintain a repeatable effort. This can improve aerobic capacity and VO₂ max. Warm up for 6–10 minutes before the intervals. Your configured targets take precedence.",
                    norwegian: "Klassisk 4×4 består av fire drag på fire minutter, vanligvis rundt 85–95 % av makspuls. Start kontrollert, øk intensiteten gradvis og hold en fart du kan gjenta. Økta kan forbedre aerob kapasitet og VO₂ maks. Varm opp rolig til moderat i 6–10 minutter før intervallene. Dine valgte mål gjelder foran veiledningen."
                )
            } else if isHill {
                tip = ATHLTHLocalization.choose(
                    english: "Use short, controlled steps uphill and steady effort rather than chasing flat-ground pace.",
                    norwegian: "Bruk korte, kontrollerte steg i motbakken og jevn innsats fremfor å jage tempo fra flat vei."
                )
            } else if shortEfforts {
                tip = ATHLTHLocalization.choose(
                    english: "Accelerate smoothly and keep the efforts repeatable. Heart rate can lag during short intervals; do not sprint all-out simply to reach a zone.",
                    norwegian: "Øk farten kontrollert og hold dragene jevne. Pulsen kan ligge etter på korte intervaller; ikke sprint maksimalt bare for å nå en pulssone."
                )
            } else if distanceEfforts {
                tip = ATHLTHLocalization.choose(
                    english: "Distribute your effort evenly across the prescribed distance. Avoid starting too fast and keep enough reserve for the remaining repeats.",
                    norwegian: "Fordel innsatsen jevnt over valgt distanse. Unngå å åpne for hardt og behold overskudd til de resterende dragene."
                )
            } else {
                tip = ATHLTHLocalization.choose(
                    english: "Keep the intensity repeatable throughout the interval set. Finish with enough control to recover before the next effort.",
                    norwegian: "Hold en intensitet du kan gjenta gjennom hele intervallserien. Avslutt draget med nok kontroll til å hente deg inn før neste."
                )
            }
            instruction = base + "\n\n" + tip
        } else if block.kind == .exercise {
            instruction = ATHLTHLocalization.choose(
                english: "Perform the exercise with controlled technique and follow the planned sets, repetitions and load.",
                norwegian: "Utfør øvelsen med kontrollert teknikk og følg planlagte sett, repetisjoner og belastning."
            )
        } else {
            instruction = ATHLTHLocalization.choose(
                english: "Follow the prescribed duration, intensity and instructions for this step.",
                norwegian: "Følg planlagt varighet, intensitet og instruksjoner for denne deløkten."
            )
        }

        let notes = block.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Detail(
            context: context,
            instructions: [instruction, notes].compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }.joined(separator: "\n\n"),
            zone: zone
        )
    }
}

/// A proper step-inspection surface for both the library and saved recipes.
/// Previously this screen showed only title + combined targetText and left
/// most of a large iPad sheet blank, concealing executable targets.
struct ATHLTHWorkoutStepDetails: View {
    let block: WorkoutTemplateBlock
    let displayTitle: String
    let maximumHeartRateBPM: Double?
    let suggestion: String?
    var suggestedZones: ClosedRange<Int>? = nil
    var showMissingHeartRateHint = true
    var recipe: [WorkoutTemplateBlock] = []

    private var ink: Color { ATHLTHPlanDesign.ink }
    private var accent: Color { ATHLTHPlanDesign.accentInk }
    private var muted: Color { ATHLTHPlanDesign.secondaryInk }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var isRecovery: Bool {
        block.resolvedPhase == .recovery || block.kind == .rest
    }

    private var zone: String? {
        ATHLTHWorkoutStepTargetSummary.zoneLabel(for: block)
    }

    private var zonePercent: ClosedRange<Int>? {
        ATHLTHWorkoutStepTargetSummary.percentRange(for: block)
    }

    private var bpmRange: ClosedRange<Int>? {
        ATHLTHPlannedHeartRatePreview.expectedBPM(
            for: block,
            maximumBPM: maximumHeartRateBPM, suggestedZones: suggestedZones
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 9) {
                Label(
                    ATHLTHWorkoutStepTargetSummary.phaseDescription(for: block),
                    systemImage: isRecovery ? "pause.circle" : block.kind.systemImage
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)

                Text(displayTitle)
                    .font(.system(size: 27, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)

                Text(tr(
                    "Prescribed targets from this workout",
                    "Planlagte mål for denne øktdelen"
                ))
                .font(.subheadline)
                .foregroundStyle(muted)
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10),
                          GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                if let seconds = block.durationSeconds, seconds > 0 {
                    targetTile(
                        tr("Duration", "Varighet"),
                        ATHLTHWorkoutStepCopy.duration(seconds),
                        symbol: "timer"
                    )
                }
                if let distance = block.distanceMeters, distance > 0 {
                    targetTile(
                        tr("Distance", "Distanse"),
                        distance >= 1000
                            ? String(format: "%.2f km", distance / 1000)
                            : "\(Int(distance.rounded())) m",
                        symbol: "point.topleft.down.to.point.bottomright.curvepath"
                    )
                }
                if let zone {
                    targetTile(
                        tr("Heart-rate zone", "Pulssone"),
                        zone,
                        symbol: "heart"
                    )
                }
                if let pace = block.targetPaceSecondsPerKilometer,
                   pace.isFinite, pace > 0 {
                    let seconds = Int(pace.rounded())
                    let treadmill = block.isIndoor == true && block.treadmillInclinePercent != nil
                    targetTile(
                        treadmill ? tr("Target speed", "Målfart") : tr("Target pace", "Måltempo"),
                        treadmill ? String(format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), 3600 / pace) : String(format: "%d:%02d /km", seconds / 60, seconds % 60),
                        symbol: "speedometer"
                    )
                }
                if let incline = block.treadmillInclinePercent,
                   incline.isFinite, (0...20).contains(incline) {
                    targetTile(
                        tr("Incline", "Stigning"),
                        String(format: "%.1f %%", incline),
                        symbol: "mountain.2"
                    )
                }
                if let sets = block.setCount, sets > 0 {
                    targetTile(tr("Sets", "Sett"), "\(sets)", symbol: "square.stack.3d.up")
                }
                if let repetitions = block.repetitions, repetitions > 0 {
                    let maximum = block.targetRepetitionsMaximum
                    let detail = maximum.map {
                        $0 > repetitions ? "\(repetitions)–\($0)" : "\(repetitions)"
                    } ?? "\(repetitions)"
                    targetTile(tr("Repetitions", "Repetisjoner"), detail,
                               symbol: "repeat")
                }
                if let rest = block.restBetweenSetsSeconds, rest > 0 {
                    targetTile(tr("Set rest", "Settpause"),
                               ATHLTHWorkoutStepCopy.duration(rest),
                               symbol: "pause.circle")
                }
                if let rir = block.targetRepsInReserve, (0...10).contains(rir) {
                    targetTile(tr("Reps in reserve", "Repetisjoner i reserve"),
                               "\(rir) RIR", symbol: "gauge.medium")
                }
                if let movementTempo = block.targetMovementTempo,
                   !movementTempo.isEmpty {
                    targetTile(tr("Movement tempo", "Bevegelsestempo"),
                               movementTempo, symbol: "timer")
                }
                if let power = block.targetVMAPercent, power.isFinite {
                    targetTile(tr("VMA target", "VMA-mål"),
                               String(format: "%.0f %%", power), symbol: "gauge")
                }
                if let intensity = block.targetIntensityType,
                   !intensity.isEmpty {
                    targetTile(tr("Intensity type", "Intensitetstype"),
                               intensity, symbol: "flame")
                }
                if let metres = block.targetElevationGainMeters,
                   metres.isFinite {
                    targetTile(tr("Elevation gain", "Høydemeter"),
                               String(format: "%.0f m", metres),
                               symbol: "mountain")
                }
                if let gradient = block.targetGradientPercent,
                   gradient.isFinite {
                    targetTile(tr("Outdoor gradient", "Stigning ute"),
                               String(format: "%.1f %%", gradient),
                               symbol: "mountain.2")
                }
                if let terrain = block.targetTerrainType,
                   !terrain.isEmpty {
                    targetTile(tr("Terrain", "Terreng"),
                               ATHLTHZonedLocalization.text(terrain),
                               symbol: "map")
                }
                if let index = block.sourceSupersetGroupIndex {
                    targetTile(tr("Source superset", "Supersettgruppe"),
                               "\(index)", symbol: "square.stack")
                }
                if let choices = block.sourceLoadAlternativesKilograms,
                   !choices.isEmpty {
                    targetTile(
                        tr("Race load options", "Vektalternativer"),
                        choices.map { String(format: "%g kg", $0) }
                            .joined(separator: " / "),
                        symbol: "dumbbell"
                    )
                }
                if let load = block.targetWeightKilograms, load >= 0 {
                    targetTile(tr("Planned weight", "Planlagt vekt"),
                               String(format: "%.1f kg", load),
                               symbol: "dumbbell")
                }
                if let rpe = block.targetEffortRPE, (1...10).contains(rpe) {
                    targetTile(
                        tr("Effort", "Anstrengelse"),
                        "\(rpe)/10",
                        symbol: "bolt"
                    )
                }
            }

            if let zone, let zonePercent {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(
                            tr("Target heart-rate intensity", "Målintensitet for puls"),
                            systemImage: "heart.text.square"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        Spacer(minLength: 2)
                        Text(zone)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(accent)
                    }

                    HStack(spacing: 5) {
                        ForEach(1...5, id: \.self) { index in
                            let active = ATHLTHWorkoutStepTargetSummary
                                .highlightedZones(for: block).contains(index)
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(active
                                        ? accent
                                        : ATHLTHPlanDesign.selectedSurface)
                                    .frame(height: 12)
                                Text("Z\(index)")
                                    .font(.caption2.weight(active ? .bold : .regular))
                                    .foregroundStyle(active ? ink : muted)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityLabel(
                        tr("Target zone ", "Målsone ") + zone
                    )

                    Text("\(zonePercent.lowerBound)–\(zonePercent.upperBound) % " +
                         tr("of maximum heart rate", "av makspuls"))
                        .font(.subheadline)
                        .foregroundStyle(ink)

                    if let bpmRange {
                        Label(
                            tr("Estimated from your heart-rate profile: ",
                               "Beregnet fra makspulsen i profilen din: ") +
                            "\(bpmRange.lowerBound)–\(bpmRange.upperBound) bpm",
                            systemImage: "waveform.path.ecg"
                        )
                        .font(.caption)
                        .foregroundStyle(muted)
                    } else if showMissingHeartRateHint {
                        Text(tr(
                            "Set your maximum heart rate in your profile to see an estimated bpm range.",
                            "Legg inn makspuls i profilen for å se beregnet pulsområde i slag/min."
                        ))
                        .font(.caption)
                        .foregroundStyle(muted)
                    }
                }
                .padding(16)
                .background(
                    ATHLTHPlanDesign.selectedSurface.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 18)
                )
                .accessibilityIdentifier("athlth-workout-step-structured-zone")
            } else if let suggestion {
                if let bpmRange {
                    Label(tr("Estimated target", "Estimert pulsmål") + " · \(bpmRange.lowerBound)–\(bpmRange.upperBound) bpm", systemImage: "heart")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(accent)
                }
                Label(suggestion, systemImage: "heart")
                    .font(.subheadline)
                    .foregroundStyle(accent)
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 16)
                    )
            }

            let instructions = (block.kind == .run || block.isRestOrActiveRecovery)
                ? ATHLTHWorkoutStepGuidance.detail(for: block, in: recipe).instructions
                : ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block).notes
            if let notes = instructions,
               !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text(tr("Workout instructions", "Instruksjoner"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                    Text(notes)
                        .font(.subheadline)
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
            }

            if block.durationSeconds == nil && block.distanceMeters == nil {
                Label(
                    tr("No time or distance was specified for this step.",
                       "Ingen bestemt tid eller distanse er oppgitt for denne delen."),
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(muted)
            }

            Text(tr(
                "These are workout targets, not recorded results. Edit your personal copy in My Workouts to change the prescription.",
                "Dette er øktmål, ikke registrerte resultater. Rediger din egen kopi under Mine økter for å endre målene."
            ))
            .font(.caption)
            .foregroundStyle(muted)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("athlth-workout-step-structured-details")
    }

    private func targetTile(
        _ label: String,
        _ value: String,
        symbol: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(label.uppercased(), systemImage: symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(accent)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .padding(13)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }
}
