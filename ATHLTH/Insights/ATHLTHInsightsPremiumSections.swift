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

    /// Groups that make sense as the focus of a workout, most ready first.
    private static let workoutGroups = ["Chest", "Back", "Shoulders", "Arms", "Core",
                                        "Glutes", "Quads", "Hamstrings", "Calves"]

    static func readyGroups(_ statuses: [MuscleRecoveryStatus], limit: Int = 3) -> [String] {
        Array(rankedRows(statuses)
            .filter { $0.isReady && workoutGroups.contains($0.muscleGroup) }
            .map(\.muscleGroup).prefix(limit))
    }

    /// Recorded groups that still need rest, least recovered first.
    static func restingGroups(_ statuses: [MuscleRecoveryStatus], limit: Int = 2) -> [MuscleRecoveryStatus] {
        Array(statuses.filter { !isReady($0) }.sorted {
            let left = percent($0), right = percent($1)
            return left == right ? $0.muscleGroup < $1.muscleGroup : left < right
        }.prefix(limit))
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

/// The main card of Insights: what is ready today, what needs rest and one
/// way to act on it.
struct ATHLTHInsightsMuscleCard: View, Equatable {
    let statuses: [MuscleRecoveryStatus]
    var sorenessRatings: [String: RecoverySorenessLevel] = [:]
    var canUseCoach = false
    /// Recovery moves with the clock, so the card also redraws every half hour.
    var halfHour = Int(Date().timeIntervalSince1970 / 1_800)
    var onSoreness: ((String, RecoverySorenessLevel) -> Void)? = nil
    /// Ready muscle groups, in the language of the app.
    var onCreateWorkout: (([String]) -> Void)? = nil
    @State private var showAllMuscles = false
    @State private var selectedMuscle: MuscleSelection?

    // Closures never change what is drawn.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.statuses == rhs.statuses && lhs.sorenessRatings == rhs.sorenessRatings &&
            lhs.canUseCoach == rhs.canUseCoach && lhs.halfHour == rhs.halfHour
    }

    private struct MuscleSelection: Identifiable {
        let id: String
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let rows = ATHLTHMuscleRecoveryPresentation.rows(statuses)
        let ready = ATHLTHMuscleRecoveryPresentation.readyGroups(statuses)
        let resting = ATHLTHMuscleRecoveryPresentation.restingGroups(statuses)
        var tints: [StrengthMuscleRegion: Color] = [:]
        for row in ATHLTHMuscleRecoveryPresentation.rankedRows(statuses) {
            for region in ATHLTHMuscleRecoveryPresentation.regions(row.muscleGroup) {
                tints[region] = ATHLTHMuscleRecoveryPresentation.tint(row.percent)
            }
        }
        let profile = StrengthMuscleProfile(activations: tints.keys.map {
            StrengthMuscleActivation(region: $0, score: 1)
        })
        return VStack(alignment: .leading, spacing: 16) {
            Text(tr("Your muscle recovery", "Din muskelrestitusjon"))
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHInsightsStyle.ink)
                .accessibilityAddTraits(.isHeader)

            muscleMap(profile, tints: tints)
                .frame(maxWidth: 380)
                .frame(maxWidth: .infinity)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { legend }
                VStack(alignment: .leading, spacing: 5) { legend }
            }
            .font(.caption)
            .foregroundStyle(ATHLTHInsightsStyle.muted)
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 12) {
                if !ready.isEmpty {
                    summaryRow(icon: "checkmark.circle.fill", tint: ATHLTHInsightsStyle.accent,
                               title: tr("Ready today", "Klar i dag"), detail: names(ready))
                }
                ForEach(resting, id: \.muscleGroup) { status in
                    summaryRow(icon: "clock", tint: ATHLTHMuscleRecoveryPresentation.tint(
                                   ATHLTHMuscleRecoveryPresentation.percent(status)),
                               title: recoveryCoachMuscleName(status.muscleGroup), detail: readyTime(status))
                }
            }

            if !ready.isEmpty, let onCreateWorkout {
                Button { onCreateWorkout(ready.map(recoveryCoachMuscleName)) } label: {
                    Label(canUseCoach ? tr("Create a workout with Coach", "Lag økt med Coach")
                                      : tr("Find a workout", "Finn en økt"),
                          systemImage: canUseCoach ? "sparkles" : "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(ATHLTHInsightsStyle.ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint(names(ready))
                .accessibilityIdentifier("athlth-insights-create-workout")
            }

            DisclosureGroup(isExpanded: $showAllMuscles) {
                VStack(spacing: 14) {
                    ForEach(rows) { row in
                        muscleRow(row)
                    }
                }.padding(.top, 12)
            } label: {
                Text(tr("All muscle groups", "Alle muskelgrupper"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHInsightsStyle.ink)
                    .frame(minHeight: 44)
            }
            .tint(ATHLTHInsightsStyle.accent)

            Text(tr("Estimate from training and check-ins in the last 14 days, not a measurement.",
                    "Estimat fra trening og innsjekk siste 14 dager, ikke en måling."))
                .font(.caption)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .athlthInsightsSurface()
        .sheet(item: $selectedMuscle) { selection in
            muscleDetail(selection.id)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func names(_ groups: [String]) -> String {
        let names = groups.map(recoveryCoachMuscleName)
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + tr(" and ", " og ") + last.lowercased()
    }

    private func readyTime(_ status: MuscleRecoveryStatus) -> String {
        guard let seconds = status.estimatedTimeToRecovery(
            percent: ATHLTHMuscleRecoveryPresentation.readyPercent), seconds > 0 else {
            return tr("Needs a new check-in", "Trenger ny innsjekk")
        }
        let hours = max(1, Int((seconds / 3_600).rounded(.up)))
        return hours < 24 ? tr("Ready in about \(hours) h", "Klar om ca. \(hours) t")
            : tr("Ready in about \(Int((Double(hours) / 24).rounded(.up))) d",
                 "Klar om ca. \(Int((Double(hours) / 24).rounded(.up))) d")
    }

    private func summaryRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).fontWeight(.semibold)
            Spacer(minLength: 8)
            Text(detail)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(ATHLTHInsightsStyle.ink)
        .accessibilityElement(children: .combine)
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
            .frame(height: 290)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Estimated recovery by muscle group", norwegian: "Estimert restitusjon per muskelgruppe"))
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
