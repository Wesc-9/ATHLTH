import SwiftUI

enum ATHLTHInsightsStyle {
    static var ink: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.primaryText : Color(red: 0.11, green: 0.13, blue: 0.16) }
    static var muted: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.mutedText : Color(red: 0.41, green: 0.43, blue: 0.46) }
    static var accent: Color { ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.planGoldInk : Color(red: 0.68, green: 0.53, blue: 0.34) }
    static var subtleAccent: Color { ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.planGoldRule : Color(red: 0.77, green: 0.77, blue: 0.72) }
    static var track: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.planGoldRule : Color(red: 0.92, green: 0.92, blue: 0.90) }
    static var canvas: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.canvasTop : Color(red: 0.985, green: 0.984, blue: 0.977) }
}

private struct ATHLTHInsightsSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.white, in: RoundedRectangle(cornerRadius: 24,
                                                        style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(ATHLTHInsightsStyle.track, lineWidth: 0.8)
            }
            .shadow(color: ATHLTHInsightsStyle.ink.opacity(0.035),
                    radius: 15, y: 5)
    }
}

extension View {
    func athlthInsightsSurface() -> some View {
        modifier(ATHLTHInsightsSurfaceModifier())
    }
}

/// Insights uses the same editorial navigation and colors as Train.
/// The sections filter presentation only; none change health or workout data.
enum ATHLTHInsightsSection: String, CaseIterable, Identifiable {
    case overview, training, development

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
        case .training: return ATHLTHLocalization.choose(english: "Training", norwegian: "Trening")
        case .development: return ATHLTHLocalization.choose(english: "Trends", norwegian: "Utvikling")
        }
    }
}

/// The same translucent segmented selector used by Train Today,
/// sized for three clear destinations on iPhone.
struct ATHLTHInsightsNavigation: View {
    @Binding var selection: ATHLTHInsightsSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: ATHLTHTrainDesign.headerTabSpacing) {
            ForEach(ATHLTHInsightsSection.allCases) { section in
                let active = selection == section
                Button {
                    guard selection != section else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        selection = section
                    }
                } label: {
                    Text(section.title)
                        .font(.caption.weight(active ? .semibold : .medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.78)
                        .foregroundStyle(active ? ATHLTHInsightsStyle.ink :
                                         ATHLTHInsightsStyle.ink.opacity(0.76))
                        .frame(
                            minWidth: ATHLTHTrainDesign.headerTabHeight,
                            maxWidth: dynamicTypeSize.isAccessibilitySize
                                ? .infinity
                                : (section == .development
                                    ? ATHLTHTrainDesign.headerWideTabWidth
                                    : ATHLTHTrainDesign.headerTabWidth),
                            minHeight: ATHLTHTrainDesign.headerTabHeight
                        )
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 12,
                                                style: .continuous)
                                    .fill(ATHLTHTheme.isMidnight ? ATHLTHTheme.surfaceStone : Color.white.opacity(0.96))
                                    .shadow(color: .black.opacity(0.07), radius: 3, y: 2)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(ATHLTHTrainDesign.headerTabPadding)
        .background(ATHLTHTrainDesign.paper.opacity(0.97),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(ATHLTHTrainDesign.rule.opacity(0.42), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(color: ATHLTHTrainDesign.ink.opacity(0.08), radius: 9, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Insights sections", norwegian: "Innsiktfaner"))
    }
}

/// Completed, muscle-attributed strength training is the only source of this
/// activity estimate. It is not a clinical assessment of muscle fatigue.
struct ATHLTHInsightsMuscleSummary {
    let profile: StrengthMuscleProfile
    let sessionCount: Int
    /// Time-weighted equivalent weekly muscle sets, over the last 28 days.
    var weeklyLoad: [StrengthMuscleRegion: Double] = [:]
    /// The preceding twelve weeks provide a personal reference when present.
    var previousWeeklyLoad: [StrengthMuscleRegion: Double] = [:]
    var reliableBaselineRegions: Set<StrengthMuscleRegion> = []

    static let empty = ATHLTHInsightsMuscleSummary(profile: .empty, sessionCount: 0)

    struct ActivityEstimate {
        let weeklyLoad: [StrengthMuscleRegion: Double]
        let previousWeeklyLoad: [StrengthMuscleRegion: Double]
        let reliableBaselineRegions: Set<StrengthMuscleRegion>
    }

    /// Half-life affects the age of the logged training, NOT tissue recovery.
    /// The denominator converts an exponentially weighted 28-day sum back
    /// into weekly-equivalent sets, rather than forcing the peak to 100%.
    static func estimateActivity(
        samples: [(date: Date, profile: StrengthMuscleProfile)],
        at now: Date
    ) -> ActivityEstimate {
        let recentDays = 28.0
        let previousDays = 84.0
        let halfLifeDays = 10.0
        let dailyDecay = log(2.0) / halfLifeDays
        let weeklyNormalization = (1 - exp(-dailyDecay * recentDays))
            / (dailyDecay * 7.0)

        var weighted: [StrengthMuscleRegion: Double] = [:]
        var previousTotal: [StrengthMuscleRegion: Double] = [:]
        var previousWeeks: [StrengthMuscleRegion: Set<Date>] = [:]
        var previousExposureCount: [StrengthMuscleRegion: Int] = [:]
        let calendar = Calendar.current

        for sample in samples {
            let ageDays = now.timeIntervalSince(sample.date) / 86_400
            guard ageDays >= 0, ageDays < recentDays + previousDays else {
                continue
            }
            for activation in sample.profile.activations {
                guard activation.score.isFinite, activation.score > 0 else {
                    continue
                }
                if ageDays < recentDays {
                    weighted[activation.region, default: 0] +=
                        activation.score * exp(-dailyDecay * ageDays)
                } else {
                    previousTotal[activation.region, default: 0] += activation.score
                    previousExposureCount[activation.region, default: 0] += 1
                    let weekStart = calendar.dateInterval(
                        of: .weekOfYear, for: sample.date
                    )?.start ?? calendar.startOfDay(for: sample.date)
                    previousWeeks[activation.region, default: []].insert(weekStart)
                }
            }
        }

        let reference = previousTotal.mapValues { $0 / (previousDays / 7.0) }
        let reliable = Set(reference.keys.filter { region in
            (previousExposureCount[region] ?? 0) >= 3 &&
                (previousWeeks[region]?.count ?? 0) >= 3
        })
        return ActivityEstimate(
            weeklyLoad: weighted.mapValues { $0 / weeklyNormalization },
            previousWeeklyLoad: reference,
            reliableBaselineRegions: reliable
        )
    }

    static func make(from history: [StrengthWorkoutLog], at now: Date = Date()) -> Self {
        let recentCutoff = now.addingTimeInterval(-28 * 86_400)
        let historyCutoff = now.addingTimeInterval(-112 * 86_400)
        // Incomplete, future and zero-working-set logs must not inflate the map.
        let usable = history.filter {
            $0.isFinished && $0.totalWorkingSets > 0 &&
                $0.startedAt >= historyCutoff && $0.startedAt <= now
        }

        var samples: [(date: Date, profile: StrengthMuscleProfile)] = []
        var values: [StrengthMuscleRegion: Double] = [:]
        var primary: Set<StrengthMuscleRegion> = []
        var secondary: Set<StrengthMuscleRegion> = []
        var recentCount = 0

        for workout in usable {
            let profile = StrengthMuscleProfileBuilder
                .make(
                    workout: workout,
                    library: [],
                    completedWorkingSetsOnly: true
                ).profile
            samples.append((date: workout.startedAt, profile: profile))
            guard workout.startedAt >= recentCutoff else { continue }
            recentCount += 1
            for activation in profile.activations
                where activation.score.isFinite && activation.score > 0 {
                values[activation.region, default: 0] += activation.score
            }
            primary.formUnion(profile.primaryRegions)
            secondary.formUnion(profile.secondaryRegions)
        }

        guard recentCount > 0 else { return .empty }
        let activity = estimateActivity(samples: samples, at: now)
        return ATHLTHInsightsMuscleSummary(
            profile: StrengthMuscleProfile(
                activations: values.map {
                    StrengthMuscleActivation(region: $0.key, score: $0.value)
                },
                primaryRegions: primary,
                secondaryRegions: secondary
            ),
            sessionCount: recentCount,
            weeklyLoad: activity.weeklyLoad,
            previousWeeklyLoad: activity.previousWeeklyLoad,
            reliableBaselineRegions: activity.reliableBaselineRegions
        )
    }
}

/// Percentage of a training-activity reference, NOT percent muscle exhaustion.
/// A conservative minimum reference protects sparse histories from exaggeration.
struct ATHLTHInsightsMuscleFocus: Identifiable {
    let region: StrengthMuscleRegion
    let percentage: Int
    let score: Double
    let needsLoadBalanceAttention: Bool
    var id: StrengthMuscleRegion { region }
}

enum ATHLTHInsightsMuscleRanking {
    /// Heuristic reference: 12 effective working sets per week per muscle.
    /// Personal history can increase this reference, but never make it tiny.
    private static let minimumWeeklyReference = 12.0

    static func all(_ summary: ATHLTHInsightsMuscleSummary) -> [ATHLTHInsightsMuscleFocus] {
        summary.profile.activations.compactMap { item in
            guard item.score.isFinite && item.score > 0 else { return nil }
            let weekly = summary.weeklyLoad[item.region] ?? item.score
            guard weekly.isFinite, weekly > 0 else { return nil }
            let baseline = summary.reliableBaselineRegions.contains(item.region)
                ? (summary.previousWeeklyLoad[item.region] ?? 0) : 0
            let target = max(minimumWeeklyReference, baseline * 1.25)
            let fraction = min(max(weekly / target, 0), 1)
            // 100% is earned only at a meaningful dose, not awarded to the
            // largest logged muscle just because it is ranked first.
            let percentage = Int((fraction * 100).rounded())
            let unusuallyElevated = summary.reliableBaselineRegions.contains(item.region)
                && summary.sessionCount >= 3 && baseline >= 3
                && weekly >= minimumWeeklyReference
                && weekly >= baseline * 1.5
                && percentage >= 85

            return ATHLTHInsightsMuscleFocus(
                region: item.region,
                percentage: percentage,
                score: weekly,
                needsLoadBalanceAttention: unusuallyElevated
            )
        }.sorted {
            if $0.percentage != $1.percentage {
                return $0.percentage > $1.percentage
            }
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.region.rawValue < $1.region.rawValue
        }
    }

    static func extremes(_ summary: ATHLTHInsightsMuscleSummary)
    -> (most: [ATHLTHInsightsMuscleFocus], least: [ATHLTHInsightsMuscleFocus]) {
        let sorted = all(summary)
        let high = Array(sorted.prefix(2))
        let highRegions = Set(high.map(\.region))
        let low = Array(sorted.reversed().filter {
            !highRegions.contains($0.region)
        }.prefix(2))
        return (high, low)
    }
}

/// One presentation scale for the shared recovery engine. Missing muscle
/// evidence starts at 100% in this display only; it is not measured recovery.
enum ATHLTHMuscleRecoveryPresentation {
    static let groups = ["Chest", "Back", "Lower Back", "Shoulders", "Arms",
                         "Core", "Glutes", "Adductors", "Hip Flexors",
                         "Quads", "Hamstrings", "Calves", "Shins"]

    static let readyPercent = MuscleRecoveryStatus.readyPercent

    struct Row: Identifiable, Equatable {
        let muscleGroup: String
        let percent: Int
        let hasEvidence: Bool
        var id: String { muscleGroup }
        var isReady: Bool { percent >= ATHLTHMuscleRecoveryPresentation.readyPercent }
    }

    /// Complete the display without inventing underlying workout or Coach evidence.
    static func rows(_ statuses: [MuscleRecoveryStatus]) -> [Row] {
        let byGroup = Dictionary(statuses.map { ($0.muscleGroup, $0) },
                                 uniquingKeysWith: { first, _ in first })
        return groups.map { group in
            let status = byGroup[group]
            return Row(muscleGroup: group, percent: status.map(percent) ?? 100,
                       hasEvidence: status != nil)
        }
    }

    static func rankedRows(_ statuses: [MuscleRecoveryStatus]) -> [Row] {
        // Preserve previously supported recorded groups outside the fixed overview.
        let extra = statuses.filter { !groups.contains($0.muscleGroup) }.map {
            Row(muscleGroup: $0.muscleGroup, percent: percent($0), hasEvidence: true)
        }
        return (rows(statuses) + extra).sorted {
            if $0.percent != $1.percent { return $0.percent > $1.percent }
            if $0.hasEvidence != $1.hasEvidence { return $0.hasEvidence }
            return $0.muscleGroup < $1.muscleGroup
        }
    }

    static func isReady(_ status: MuscleRecoveryStatus) -> Bool {
        percent(status) >= readyPercent
    }

    static func percent(_ status: MuscleRecoveryStatus) -> Int {
        Int((status.readinessScore * 100).rounded())
    }

    static func categoryTitle(_ percent: Int) -> String {
        switch percent {
        case readyPercent...: return ATHLTHLocalization.choose(english: "Ready to train", norwegian: "Klar for trening")
        case 70..<readyPercent: return ATHLTHLocalization.choose(english: "Light load", norwegian: "Lett belastning")
        case 40..<70: return ATHLTHLocalization.choose(english: "Moderate load", norwegian: "Moderat belastning")
        default: return ATHLTHLocalization.choose(english: "High load", norwegian: "Høy belastning")
        }
    }

    static func tint(_ percent: Int) -> Color {
        switch percent {
        case readyPercent...: return ATHLTHInsightsStyle.accent
        case 70..<readyPercent: return ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.recoveryBlue : Color(red: 0.78, green: 0.64, blue: 0.40)
        case 40..<70: return Color(red: 0.86, green: 0.52, blue: 0.22)
        default: return Color(red: 0.79, green: 0.29, blue: 0.26)
        }
    }

    static func regions(_ group: String) -> [StrengthMuscleRegion] {
        switch group {
        case "Chest": return [.chest]
        case "Back": return [.lats, .traps, .upperBack]
        case "Lower Back": return [.lowerBack]
        case "Shoulders": return [.frontDelts, .sideDelts, .rearDelts]
        case "Arms": return [.biceps, .triceps, .forearms]
        case "Core": return [.abs, .obliques, .serratus]
        case "Glutes": return [.glutes, .outerHip]
        case "Adductors": return [.innerThigh]
        case "Hip Flexors": return [.hipFlexors]
        case "Quads": return [.quads]
        case "Hamstrings": return [.hamstrings]
        case "Calves": return [.calves]
        case "Shins": return [.shins]
        default: return []
        }
    }
}

struct ATHLTHInsightsMuscleCard: View {
    let statuses: [MuscleRecoveryStatus]
    var sorenessRatings: [String: RecoverySorenessLevel] = [:]
    var onSoreness: ((String, RecoverySorenessLevel) -> Void)? = nil
    @State private var showAllMuscles = false
    @State private var selectedMuscle: MuscleSelection?

    private struct MuscleSelection: Identifiable {
        let id: String
    }

    var body: some View {
        let rows = ATHLTHMuscleRecoveryPresentation.rows(statuses)
        let ranked = ATHLTHMuscleRecoveryPresentation.rankedRows(statuses)
        let ready = Array(ranked.filter(\.isReady).prefix(2))
        let rest = Array(ranked.reversed().filter { !$0.isReady }.prefix(2))
        var tints: [StrengthMuscleRegion: Color] = [:]
        for row in ranked {
            for region in ATHLTHMuscleRecoveryPresentation.regions(row.muscleGroup) {
                tints[region] = ATHLTHMuscleRecoveryPresentation.tint(row.percent)
            }
        }
        let profile = StrengthMuscleProfile(activations: tints.keys.map {
            StrengthMuscleActivation(region: $0, score: 1)
        })
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(ATHLTHLocalization.choose(english: "Your muscle recovery", norwegian: "Din muskelrestitusjon"),
                      systemImage: "figure.strengthtraining.traditional")
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                Spacer(minLength: 3)
                Text(ATHLTHLocalization.choose(english: "14 days", norwegian: "14 dager"))
                    .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    muscleMap(profile, tints: tints).frame(width: 144)
                    ranking(ready: ready, rest: rest).frame(minWidth: 145)
                }
                VStack(spacing: 12) {
                    muscleMap(profile, tints: tints).frame(maxWidth: 220)
                    ranking(ready: ready, rest: rest)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { legend }
                VStack(alignment: .leading, spacing: 5) { legend }
            }
            .font(.caption2)
            .foregroundStyle(ATHLTHInsightsStyle.muted)

            DisclosureGroup(isExpanded: $showAllMuscles) {
                VStack(spacing: 12) {
                    ForEach(rows) { row in
                        muscleRow(row)
                    }
                }.padding(.top, 12)
            } label: {
                Text(ATHLTHLocalization.choose(english: "All muscle groups", norwegian: "Alle muskelgrupper"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
            }
            .tint(ATHLTHInsightsStyle.accent)
            .padding(12)
            .background(ATHLTHInsightsStyle.canvas, in: RoundedRectangle(cornerRadius: 15))

            Text(ATHLTHLocalization.choose(
                english: "Estimated recovery from the last 14 days of recorded training and check-ins. Without muscle-specific data, 100% is the starting value. It is not a measurement or a guarantee that training is safe.",
                norwegian: "Estimert restitusjon fra de siste 14 dagenes registrerte trening og innsjekk. Uten muskelspesifikke data er 100 % startverdien. Det er ikke en måling eller en garanti for at trening er trygg."
            ))
            .font(.caption2).foregroundStyle(ATHLTHInsightsStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(17)
        .athlthInsightsSurface()
        .sheet(item: $selectedMuscle) { selection in
            muscleDetail(selection.id)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func muscleDetail(_ group: String) -> some View {
        let status = statuses.first { $0.muscleGroup == group }
        let callback: ((RecoverySorenessLevel) -> Void)?
        if let onSoreness { callback = { level in onSoreness(group, level) } }
        else { callback = nil }
        return ATHLTHMuscleRecoveryDetail(
            group: group, status: status, initialSoreness: sorenessRatings[group],
            onSoreness: callback)
    }

    private func muscleMap(_ profile: StrengthMuscleProfile, tints: [StrengthMuscleRegion: Color]) -> some View {
        StrengthMuscleMapView(profile: profile, compact: true, style: .activation,
                              presentation: .insight, activationTint: ATHLTHInsightsStyle.accent,
                              regionTints: tints, onRegionTap: { region in
                if let group = ATHLTHMuscleRecoveryPresentation.groups.first(where: {
                    ATHLTHMuscleRecoveryPresentation.regions($0).contains(region)
                }) {
                    selectedMuscle = MuscleSelection(id: group)
                }
            })
            .frame(height: 190)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Estimated recovery by muscle group", norwegian: "Estimert restitusjon per muskelgruppe"))
    }

    private func ranking(ready: [ATHLTHMuscleRecoveryPresentation.Row], rest: [ATHLTHMuscleRecoveryPresentation.Row]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            rankingSection(ATHLTHLocalization.choose(english: "READY TO TRAIN", norwegian: "KLAR FOR TRENING"), rows: ready)
            rankingSection(ATHLTHLocalization.choose(english: "NEEDS RECOVERY", norwegian: "TRENGER RESTITUSJON"), rows: rest)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rankingSection(_ title: String, rows: [ATHLTHMuscleRecoveryPresentation.Row]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.caption2.weight(.bold)).tracking(0.5)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
            if rows.isEmpty {
                Text(ATHLTHLocalization.choose(english: "None in this category", norwegian: "Ingen i denne kategorien"))
                    .font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            } else {
                ForEach(rows) { row in
                    muscleRow(row)
                }
            }
        }
    }

    @ViewBuilder private var legend: some View {
        legendItem(ATHLTHMuscleRecoveryPresentation.readyPercent, ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar"))
        legendItem(70, ATHLTHLocalization.choose(english: "Light", norwegian: "Lett"))
        legendItem(40, ATHLTHLocalization.choose(english: "Moderate", norwegian: "Moderat"))
        legendItem(0, ATHLTHLocalization.choose(english: "High load", norwegian: "Høy belastning"))
    }

    private func legendItem(_ percent: Int, _ title: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(ATHLTHMuscleRecoveryPresentation.tint(percent)).frame(width: 7, height: 7)
            Text(title)
        }
    }

    private func muscleRow(_ row: ATHLTHMuscleRecoveryPresentation.Row) -> some View {
        Button {
            selectedMuscle = MuscleSelection(id: row.muscleGroup)
        } label: {
            muscleRowContent(row)
        }
        .buttonStyle(.plain)
    }

    private func muscleRowContent(_ row: ATHLTHMuscleRecoveryPresentation.Row) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(recoveryCoachMuscleName(row.muscleGroup)).font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                Spacer(minLength: 0)
                Text("\(row.percent)%")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(ATHLTHMuscleRecoveryPresentation.tint(row.percent))
            }
            GeometryReader { geometry in
                Capsule().fill(ATHLTHInsightsStyle.track)
                    .overlay(alignment: .leading) {
                        Capsule().fill(ATHLTHMuscleRecoveryPresentation.tint(row.percent))
                            .frame(width: geometry.size.width * CGFloat(row.percent) / 100)
                    }
            }.frame(height: 5)
        }
        .accessibilityElement(children: .combine)
        .contentShape(Rectangle())
        .accessibilityHint(row.hasEvidence ? ATHLTHLocalization.choose(
            english: "Opens recovery details", norwegian: "Åpner restitusjonsdetaljer") : ATHLTHLocalization.choose(
            english: "Starting value, no recorded muscle-specific data. Opens details.",
            norwegian: "Startverdi, ingen registrerte muskelspesifikke data. Åpner detaljer."))
    }
}

private struct ATHLTHMuscleRecoveryDetail: View {
    @Environment(\.dismiss) private var dismiss
    let group: String
    let status: MuscleRecoveryStatus?
    let onSoreness: ((RecoverySorenessLevel) -> Void)?
    @State private var selectedSoreness: RecoverySorenessLevel?

    init(group: String, status: MuscleRecoveryStatus?, initialSoreness: RecoverySorenessLevel?,
         onSoreness: ((RecoverySorenessLevel) -> Void)?) {
        self.group = group
        self.status = status
        self.onSoreness = onSoreness
        _selectedSoreness = State(initialValue: initialSoreness)
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    if let status {
                        recordedDetails(status)
                    } else {
                        Text(tr("No muscle-specific training load recorded in the last 14 days. 100% is the model's starting value.",
                                "Ingen muskelspesifikk treningsbelastning registrert de siste 14 dagene. 100 % er modellens startverdi."))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHInsightsStyle.muted)
                    }
                    if let onSoreness {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("Muscle soreness today", "Muskelømhet i dag")).font(.headline)
                            ForEach(RecoverySorenessLevel.allCases) { level in
                                Button {
                                    selectedSoreness = level
                                    onSoreness(level)
                                } label: {
                                    HStack {
                                        Text(level.title)
                                        Spacer()
                                        if selectedSoreness == level { Image(systemName: "checkmark.circle.fill") }
                                    }
                                    .padding(11)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(ATHLTHInsightsStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selectedSoreness == level ? .isSelected : [])
                            }
                        }
                    }
                    Text(tr("This is an estimate, not a measurement of physiological recovery. Soreness can change the estimate; a new check-in may be needed.",
                            "Dette er et estimat, ikke en måling av fysiologisk restitusjon. Muskelømhet kan endre estimatet, og en ny innsjekk kan være nødvendig."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                }
                .padding(20)
            }
            .foregroundStyle(ATHLTHInsightsStyle.ink)
            .navigationTitle(recoveryCoachMuscleName(group))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
        }
    }

    private var summary: some View {
        let percent = status.map(ATHLTHMuscleRecoveryPresentation.percent) ?? 100
        let tint = ATHLTHMuscleRecoveryPresentation.tint(percent)
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(ATHLTHInsightsStyle.track, lineWidth: 7)
                Circle().trim(from: 0, to: CGFloat(percent) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(percent)%").font(.title3.weight(.semibold)).monospacedDigit()
            }
            .frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Estimated recovery", "Estimert restitusjon")).font(.headline)
                Text(status == nil ? tr("Starting value", "Startverdi") : ATHLTHMuscleRecoveryPresentation.categoryTitle(percent))
                    .font(.subheadline).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            Spacer(minLength: 0)
        }
    }

    private func recordedDetails(_ status: MuscleRecoveryStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let date = status.lastTrainedAt {
                detailRow(tr("Last loaded", "Sist belastet"), date.formatted(date: .abbreviated, time: .shortened))
            }
            if !status.primaryExerciseNames.isEmpty {
                detailRow(tr("Primary exercises", "Primære øvelser"), status.primaryExerciseNames.joined(separator: ", "))
            }
            if !status.secondaryExerciseNames.isEmpty {
                detailRow(tr("Secondary exercises", "Sekundære øvelser"), status.secondaryExerciseNames.joined(separator: ", "))
            }
            if status.completedSets > 0 {
                detailRow(tr("Recorded sets", "Registrerte sett"), String(status.completedSets))
            }
            if status.trainingMinutes > 0 {
                detailRow(tr("Recorded load", "Registrert belastning"), status.sourceSummary)
            }
            detailRow(tr("Estimated time to 80%", "Estimert tid til 80 %"), timeLabel(status.estimatedTimeToRecovery(percent: 80)))
            detailRow(tr("Estimated time to 100%", "Estimert tid til 100 %"), timeLabel(status.estimatedTimeToRecovery(percent: 100)))
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title).foregroundStyle(ATHLTHInsightsStyle.muted)
            Spacer(minLength: 4)
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func timeLabel(_ seconds: TimeInterval?) -> String {
        guard let seconds else { return tr("Depends on new check-in", "Avhenger av ny innsjekk") }
        if seconds <= 0 { return tr("Reached", "Oppnådd") }
        let minutes = max(1, Int(ceil(seconds / 60)))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) " + tr("h", "t") + " \(minutes % 60) min"
    }
}

/// Only Apple Health workouts are counted: no duplicate counting of mirrored
/// ATHLTH sessions or fabricated load scores.
struct ATHLTHInsightsTrainingDay: Identifiable {
    let date: Date
    let minutes: Double
    let sessions: Int

    var id: Date { date }

    static func make(from workouts: [WorkoutSummary], at now: Date = Date()) -> [Self] {
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -6, to: end) ?? end
        var minutesByDay: [Date: Double] = [:]
        var countsByDay: [Date: Int] = [:]
        for workout in workouts {
            let day = calendar.startOfDay(for: workout.startDate)
            guard day >= start && day <= end else { continue }
            minutesByDay[day, default: 0] += max(0, workout.duration / 60)
            countsByDay[day, default: 0] += 1
        }
        return (0..<7).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: start) else {
                return nil
            }
            return Self(
                date: date,
                minutes: minutesByDay[date, default: 0],
                sessions: countsByDay[date, default: 0]
            )
        }
    }
}

