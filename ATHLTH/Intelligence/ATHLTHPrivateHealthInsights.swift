import Foundation

/// Private, read-only observations derived from recorded aggregates.
/// The model can choose approved wording but cannot change the underlying facts.
@MainActor
enum ATHLTHPrivateHealthInsights {
    private static func tr(_ norwegian: Bool, _ en: String, _ no: String) -> String {
        norwegian ? no : en
    }

    static func recovery(_ context: RecoveryAIContext, norwegian: Bool) async throws -> RecoveryAIInsight {
        let state = context.recoveryState.lowercased()
        let cautious = state.contains("recover") || state.contains("easy") ||
            state.contains("rest") || state.contains("rolig") || state.contains("restit")
        let summary: String
        if let score = context.recoveryScore, (0...100).contains(score) {
            summary = tr(norwegian, "ATHLTH's recorded recovery score is \(score)/100. It is a training signal, not a medical assessment.",
                         "ATHLTHs registrerte formscore er \(score)/100. Den er et treningssignal, ikke en medisinsk vurdering.")
        } else {
            summary = tr(norwegian, "There is no valid recovery score available. Missing data is not a sign of poor recovery.",
                         "Ingen gyldig formscore er tilgjengelig. Manglende data betyr ikke dårlig restitusjon.")
        }
        let selected = try await ATHLTHIntelligenceEngine.privateWording(feature: .recoveryInsight,
            options: [summary, summary + " " + tr(norwegian, "Consider how you feel as well.", "Ta også hensyn til hvordan du føler deg.")])
        var factors: [RecoveryAIFactor] = []
        if let sleep = context.sleepSeconds, sleep.isFinite, sleep > 0, sleep < 172800 {
            let minutes = Int(sleep / 60)
            factors.append(RecoveryAIFactor(title: tr(norwegian, "Sleep", "Søvn"),
                detail: "\(minutes / 60)\(norwegian ? "t" : "h") \(minutes % 60)m", impact: "neutral"))
        }
        if let hrv = context.hrvMilliseconds, hrv.isFinite, hrv > 0, hrv < 1000 {
            factors.append(RecoveryAIFactor(title: "HRV", detail: String(format: "%.0f ms", hrv), impact: "neutral"))
        }
        if let bpm = context.restingHeartRate, bpm.isFinite, (20...250).contains(bpm) {
            factors.append(RecoveryAIFactor(title: tr(norwegian, "Resting heart rate", "Hvilepuls"),
                detail: String(format: "%.0f bpm", bpm), impact: "neutral"))
        }
        return RecoveryAIInsight(
            headline: tr(norwegian, "Your recovery signals", "Dine restitusjonssignaler"),
            summary: selected, factors: factors,
            suggestion: RecoveryAISuggestion(
                title: cautious ? tr(norwegian, "Consider an easier day", "Vurder en roligere dag") : tr(norwegian, "Adjust to how you feel", "Tilpass etter dagsformen"),
                subtitle: tr(norwegian, "Training guidance", "Treningsveiledning"),
                reason: tr(norwegian, "The score alone cannot determine whether a workout is appropriate. Do not train through concerning symptoms.",
                    "Scoren alene avgjør ikke om en økt passer. Ikke tren gjennom bekymringsfulle symptomer.")),
            quickQuestions: [])
    }

    static func workout(_ context: WorkoutAIInsightContext, norwegian: Bool) async throws -> WorkoutAIInsight {
        let duration = ATHLTHWorkoutSummaryEngine.durationText(context.durationSeconds)
        var observations: [String] = []
        if context.durationSeconds.isFinite, context.durationSeconds > 0 {
            observations.append(tr(norwegian, "Recorded duration: ", "Registrert varighet: ") + duration + ".")
        } else {
            observations.append(tr(norwegian, "Recorded duration is unavailable.", "Registrert varighet er ikke tilgjengelig."))
        }
        if let meters = context.distanceMeters, meters.isFinite, meters > 0 {
            observations.append(tr(norwegian, "Distance: ", "Distanse: ") + ATHLTHWorkoutSummaryEngine.distanceText(meters) + ".")
        }
        if let hr = context.averageHeartRateBPM, hr.isFinite, (20...250).contains(hr) {
            observations.append(tr(norwegian, "Average heart rate: ", "Snittpuls: ") + ATHLTHWorkoutSummaryEngine.pulseText(hr) + ".")
        }
        if let sets = context.strengthTotalSets, sets > 0 {
            observations.append(tr(norwegian, "Completed sets: ", "Fullførte sett: ") + String(sets) + ".")
        }
        if let peak = context.maxHeartRateBPM, peak.isFinite, (20...250).contains(peak) {
            observations.append(tr(norwegian, "Recorded maximum heart rate: ", "Registrert makspuls i økten: ") + ATHLTHWorkoutSummaryEngine.pulseText(peak) + ".")
        }
        if let reps = context.strengthTotalReps, reps > 0 {
            observations.append(tr(norwegian, "Completed repetitions: ", "Fullførte repetisjoner: ") + String(reps) + ".")
        }
        if let volume = context.strengthTotalVolumeKilograms, volume.isFinite, volume > 0 {
            observations.append(tr(norwegian, "Recorded weight volume: ", "Registrert vektvolum: ") + volume.formatted(.number.precision(.fractionLength(0...1))) + " kg.")
        }
        let activity = context.activity.lowercased()
        if (activity.contains("running") || activity.contains("walking") || activity.contains("løp") || activity.contains("gå")),
           let meters = context.distanceMeters, meters.isFinite, meters >= 100,
           context.durationSeconds.isFinite, context.durationSeconds > 0 {
            let pace = context.durationSeconds * 1000 / meters
            if pace.isFinite, (120...1800).contains(pace) {
                observations.append(tr(norwegian, "Calculated average pace: ", "Beregnet gjennomsnittstempo: ") + ATHLTHWorkoutSummaryEngine.paceText(pace) + ".")
            }
        }
        let strength = activity.contains("strength") || activity.contains("styrke")
        let summary = observations.joined(separator: " ")
        let selected = try await ATHLTHIntelligenceEngine.privateWording(feature: .workoutInsight,
            options: [summary, observations.reversed().joined(separator: " ")])
        // Use the same wire schema the existing renderer already decodes.
        let payload: [String: Any] = [
            "headline": tr(norwegian, "Your recorded workout", "Din registrerte økt"),
            "summary": selected,
            "visualRecipe": [
                "palette": "amber", "scene": strength ? "studio" : "track",
                "light": "daylight", "motif": strength ? "pulse" : "steps",
                "energy": "steady", "variant": 1
            ]
        ]
        return try JSONDecoder().decode(WorkoutAIInsight.self, from: JSONSerialization.data(withJSONObject: payload))
    }

    /// Render only the consented snapshots. No model is needed to reproduce
    /// measured facts, and nil means a data class was not selected.
    static func trainingReview(recovery: RecoveryAIContext?,
        strength: ATHLTHCoachStrengthIntelligence.Snapshot?,
        running: ATHLTHCoachRunningIntelligence.Snapshot?,
        training: ATHLTHCoachTrainingContext.Snapshot?,
        norwegian: Bool, weekReview: ATHLTHTrainingWeekReview.Snapshot? = nil) -> String {
        func text(_ en: String, _ no: String) -> String { tr(norwegian, en, no) }
        var sections: [String] = []
        if let strength {
            var rows = [text("Strength · last \(strength.windowDays) days",
                             "Styrke · siste \(strength.windowDays) dager")]
            if strength.hasEvidence {
                rows.append(text("\(strength.completedStrengthSessions) completed sessions · \(strength.completedWorkingSets) recorded weight-based working sets",
                                 "\(strength.completedStrengthSessions) fullførte økter · \(strength.completedWorkingSets) registrerte vektbaserte arbeidssett"))
                if strength.recordedVolumeKg.isFinite, strength.recordedVolumeKg > 0 {
                    rows.append(text("Recorded external-load volume: ", "Registrert vektvolum: ") +
                        strength.recordedVolumeKg.formatted(.number.precision(.fractionLength(0...1))) + " kg")
                }
                for signal in strength.exerciseSignals.prefix(3) {
                    var parts = [signal.exercise, text("\(signal.completedSessions) sessions", "\(signal.completedSessions) økter")]
                    if let load = signal.mostRecentWorkingWeightKg, load.isFinite, load > 0 {
                        parts.append(text("recent load ", "siste registrerte vekt ") + load.formatted(.number.precision(.fractionLength(0...1))) + " kg")
                    }
                    if let estimate = signal.bestEstimatedOneRepMaxKg, estimate.isFinite, estimate > 0 {
                        parts.append(text("estimated best 1RM ", "estimert beste 1RM ") + estimate.formatted(.number.precision(.fractionLength(0...1))) + " kg")
                    }
                    switch signal.trend {
                    case "improving": parts.append(text("estimated strength improvement", "estimert styrkefremgang"))
                    case "plateau": parts.append(text("no clear estimated increase", "ingen tydelig estimert økning"))
                    default: parts.append(text("more comparable sessions needed", "trenger flere sammenlignbare økter"))
                    }
                    rows.append(parts.joined(separator: " · "))
                    if signal.recommendation == "review_small_increase" {
                        rows.append(text("Consider a small load increase only after reviewing the plan and recovery.",
                                         "Vurder en liten vektøkning først etter gjennomgang av planen og restitusjonen."))
                    }
                }
            } else {
                rows.append(text("No completed strength sessions found in this window.",
                                 "Ingen fullførte styrkeøkter funnet i denne perioden."))
            }
            sections.append(rows.joined(separator: "\n"))
        }
        if let running {
            var rows = [text("Running · last \(running.windowDays) days", "Løping · siste \(running.windowDays) dager"),
                        text("\(running.completedRuns) runs in ATHLTH running history",
                             "\(running.completedRuns) løpeøkter i ATHLTHs løpshistorikk")]
            for run in running.recentRuns.prefix(3) {
                var parts = [run.title, text("\(run.daysAgo) days ago", "for \(run.daysAgo) dager siden"),
                             run.wasUserReported ? text("user-reported", "selvrapportert") : text("recorded", "registrert")]
                if (1...1440).contains(run.durationMinutes) {
                    parts.append(text("\(run.durationMinutes) active min", "\(run.durationMinutes) aktive min"))
                }
                if let pace = run.averageWorkPaceSecondsPerKilometer, (120...1800).contains(pace) {
                    parts.append(text("work pace ", "dragtempo ") + String(format: "%d:%02d min/km", pace / 60, pace % 60))
                }
                rows.append(parts.joined(separator: " · "))
            }
            if running.completedRuns > 1 {
                rows.append(text("Pace alone does not establish fitness change; compare terrain, intensity and comparable sessions.",
                                 "Tempo alene viser ikke formendring; sammenlign underlag, intensitet og tilsvarende økter."))
            }
            sections.append(rows.joined(separator: "\n"))
        }
        if let recovery {
            var rows = [text("Recovery signals", "Restitusjonssignaler")]
            if let score = recovery.recoveryScore, (0...100).contains(score) {
                rows.append(text("ATHLTH calculated readiness: \(score)/100 (estimate, not a diagnosis).",
                                 "ATHLTHs beregnede formscore: \(score)/100 (estimat, ikke en diagnose)."))
            }
            if let sleep = recovery.sleepSeconds, sleep.isFinite, (1...172800).contains(sleep) {
                rows.append(text("Recorded sleep: ", "Registrert søvn: ") + ATHLTHWorkoutSummaryEngine.durationText(sleep))
            }
            if let hrv = recovery.hrvMilliseconds, hrv.isFinite, (1...1000).contains(hrv) {
                rows.append("HRV: " + hrv.formatted(.number.precision(.fractionLength(0))) + " ms")
            }
            if let pulse = recovery.restingHeartRate, pulse.isFinite, (20...250).contains(pulse) {
                rows.append(text("Recorded resting heart rate: ", "Registrert hvilepuls: ") + ATHLTHWorkoutSummaryEngine.pulseText(pulse))
            }
            if rows.count == 1 {
                rows.append(text("No valid recovery measurements in the supplied snapshot.",
                                 "Ingen gyldige restitusjonsmålinger i tilgjengelig grunnlag."))
            }
            rows.append(text("Use how you feel and recent load as well; the available data cannot determine medical readiness.",
                             "Ta også hensyn til dagsform og nylig belastning; tallene kan ikke avgjøre medisinsk treningsklarhet."))
            sections.append(rows.joined(separator: "\n"))
        }
        if let training {
            var rows: [String] = []
            if let title = training.planTitle {
                rows.append(text("Active plan: ", "Aktiv plan: ") + title)
                if training.upcoming.isEmpty {
                    rows.append(text("No upcoming sessions in the supplied plan snapshot.",
                                     "Ingen kommende økter i tilgjengelig planoversikt."))
                }
                for session in training.upcoming.prefix(3) {
                    var label = session.title
                    if let date = ISO8601DateFormatter().date(from: session.date) {
                        label += " · " + date.formatted(date: .abbreviated, time: .omitted)
                    }
                    if let minutes = session.durationMinutes, minutes > 0 {
                        label += " · " + text("\(minutes) planned min", "\(minutes) planlagte min")
                    }
                    rows.append(label)
                }
            }
            if !training.goalTitles.isEmpty {
                rows.append(text("Selected active goals: ", "Valgte aktive mål: ") + training.goalTitles.prefix(4).joined(separator: ", "))
            }
            if rows.isEmpty {
                rows.append(text("No plan or goals in the supplied snapshot.", "Ingen plan eller mål i tilgjengelig grunnlag."))
            }
            sections.append(rows.joined(separator: "\n"))
        }
        if let weekReview, weekReview.recordedWorkoutCount > 0, let week = weekReview.lastCompleted {
            var rows = [text("Training week", "Treningsuken"),
                        text("Last completed week: \(week.workouts) sessions over \(week.activeDays) days.",
                             "Siste avsluttede uke: \(week.workouts) økter fordelt på \(week.activeDays) dager."),
                        text("Recorded duration: ", "Registrert treningstid: ") + ATHLTHWorkoutSummaryEngine.durationText(week.seconds),
                        text("Active weeks: \(weekReview.weeksWithActivity) of the last 8 completed weeks.",
                             "Aktive uker: \(weekReview.weeksWithActivity) av de siste 8 fullførte ukene."),
                        text("This week so far: \(weekReview.current.workouts) sessions.",
                             "Denne uken så langt: \(weekReview.current.workouts) økter.")]
            if let change = weekReview.changePercent {
                let number = (change >= 0 ? "+" : "") + change.formatted(.number.precision(.fractionLength(0)))
                rows.append(text("Recorded duration vs preceding week: ", "Treningstid mot foregående uke: ") + number + " %")
            }
            rows.append(text("Duration and frequency alone do not establish fitness or intensity. Rest days are normal.",
                             "Tid og frekvens alene viser ikke form eller intensitet. Hviledager er normalt."))
            sections.append(rows.joined(separator: "\n"))
        }
        if sections.isEmpty {
            return text("No selected training evidence is available for this question.", "Ingen valgt treningsinformasjon er tilgjengelig for dette spørsmålet.")
        }
        sections.append(text("Only the supplied records are included. Missing data does not mean poor performance. No plan or workout has been changed.",
                             "Kun tilgjengelige registreringer er med. Manglende data betyr ikke dårlig prestasjon. Ingen plan eller økt er endret."))
        return sections.joined(separator: "\n\n")
    }

    static func coach(question: String, context: RecoveryAIContext?, norwegian: Bool,
                      recentQuestions: [String] = [], previousAnswer: String? = nil) async throws -> RecoveryCoachReply {
        let general = tr(norwegian,
            "I don't have a good answer to that right now. I can plan a workout, create a training plan or go through the plan you have. For symptoms, pain or illness, contact qualified healthcare personnel. What would you like help with?",
            "Det har jeg ikke et godt svar på akkurat nå. Jeg kan planlegge en økt, lage en treningsplan eller gå gjennom planen du har. Ved symptomer, smerter eller sykdom bør du kontakte helsepersonell. Hva vil du ha hjelp med?")
        let alternate = tr(norwegian,
            "For questions about symptoms, pain or illness, seek qualified healthcare advice. For exercise planning, use ATHLTH's plan tools and adjust intensity to how you feel.",
            "Ved spørsmål om symptomer, smerter eller sykdom, søk råd fra kvalifisert helsepersonell. Bruk planverktøyene i ATHLTH til treningsplanlegging og tilpass intensiteten etter dagsformen.")
        if context == nil, let reviewed = ATHLTHUniversalCoachPolicy.educationAnswer(question, norwegian: norwegian) {
            return RecoveryCoachReply(answer: reviewed.answer, quickQuestions: reviewed.questions,
                                      proposal: nil, evidenceIDs: reviewed.ids, isGeneralAnswer: true)
        }
        if context == nil, let answer = try await ATHLTHIntelligenceEngine.localGeneralCoachAnswer(
            question: question, norwegian: norwegian, recentQuestions: recentQuestions,
            previousAnswer: previousAnswer) {
            return RecoveryCoachReply(answer: answer, quickQuestions: [], proposal: nil, isGeneralAnswer: true)
        }
        var answer = try await ATHLTHIntelligenceEngine.privateWording(feature: .coachQuestion,
            options: [general, alternate], question: question)
        if let context, let score = context.recoveryScore, (0...100).contains(score) {
            answer += " " + tr(norwegian, "Your recorded recovery score is \(score)/100; it is not a diagnosis.",
                                "Din registrerte formscore er \(score)/100. Det er ikke en diagnose.")
        }
        return RecoveryCoachReply(answer: answer, quickQuestions: [], proposal: nil)
    }
}
