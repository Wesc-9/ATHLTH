import SwiftUI
import UIKit

/// Deterministic local imagery for ATHLTH training plans and their daily
/// sessions. The image must fit the workout, not just its broad category.
/// Keep the policy separate from view code so all plan layouts agree.
/// Every asset name below exists in ATHLTH/Assets.xcassets and works offline.
enum ATHLTHPlanWorkoutArtwork {
    enum TrainingScene: String {
        case stadiumIntervals
        case stadiumRace
        case trailEndurance
        case easyRun
        case uphillRunning
        case strength
        case hybrid
        case recovery
        case walking
        case cycling
    }

    static func scene(for entry: TrainingPlanCatalogEntry) -> TrainingScene {
        // The plan's identity defines its cover; do not classify every
        // marathon or consistency plan as "intervals" merely because one
        // weekly session contains speed work.
        let phrase = (
            entry.slug + " " + entry.title + " " + entry.goal + " " +
            entry.tags.joined(separator: " ")
        ).lowercased()

        if matches(phrase, ["recovery", "rest", "restitusjon", "mobility", "yoga"]) {
            return .recovery
        }
        if matches(phrase, ["hill", "mountain", "bakke", "trail", "terreng", "vertical"]) {
            return .uphillRunning
        }
        if entry.category == "hybrid" ||
           matches(phrase, ["hyrox", "hybrid", "cross_training", "functional_fitness"]) {
            return .hybrid
        }
        if entry.category == "strength" || entry.category == "muscle_focus" {
            return .strength
        }
        if matches(phrase, ["interval", "vo2", "vma", "sprint", "speed", "4x4",
                            "hurtig", "tempo_run", "threshold"]) {
            return .stadiumIntervals
        }
        if matches(phrase, ["race", "competition", "marathon", "half_marathon",
                            "10k", "5k", "konkurranse", "event", "finish"]) {
            return .stadiumRace
        }
        if matches(phrase, ["long_run", "endurance", "long_distance",
                            "langtur", "utholdenhet", "aerobic"]) {
            return .trailEndurance
        }
        if matches(phrase, ["walking", "walk", "gåtur", "hike"]) {
            return .walking
        }
        if entry.category == "running" { return .easyRun }
        return .hybrid
    }

    /// Library cards use local editorial artwork selected from the existing
    /// recipe metadata. No planned-session creation or media downloads.
    static func libraryScene(category: String, title: String, tags: [String] = [],
                             blocks: [WorkoutTemplateBlock] = []) -> TrainingScene {
        let category = category.lowercased()
        let phrase = (title + " " + tags.joined(separator: " ")).lowercased()
        switch category {
        case "strength", "muscle_focus": return .strength
        case "hybrid": return .hybrid
        case "recovery", "mobility", "stretching": return .recovery
        case "walking": return .walking
        case "cycling": return .cycling
        default: break
        }
        if matches(phrase, ["hyrox", "hybrid"]) ||
            (blocks.contains { $0.kind == .exercise } &&
             blocks.contains { $0.kind == .run && !$0.isRestOrActiveRecovery }) {
            return .hybrid
        }
        if matches(phrase, ["cycling", "sykling", "bike"]) { return .cycling }
        if category.hasPrefix("wellness") || matches(phrase, ["recovery", "restitusjon", "mobility", "yoga", "stretching"]) {
            return .recovery
        }
        if matches(phrase, ["walking", "gåtur", "hike"]) { return .walking }
        if matches(phrase, ["hill", "mountain", "bakke", "trail", "terreng"]) ||
            blocks.contains(where: { ($0.targetGradientPercent ?? 0) > 0 }) {
            return .uphillRunning
        }
        if blocks.contains(where: { $0.kind == .exercise }) { return .strength }
        if matches(phrase, ["interval", "intervall", "sprint", "vo2", "vma", "4x4", "threshold", "terskel", "fartlek", "tempo"]) ||
            blocks.contains(where: { $0.groupKind == .intervals || ($0.targetHeartRateZone ?? 0) >= 4 }) {
            return .stadiumIntervals
        }
        if matches(phrase, ["race", "competition", "konkurranse", "marathon", "maraton"]) {
            return .stadiumRace
        }
        if matches(phrase, ["long", "langtur", "endurance", "utholdenhet"]) {
            return .trailEndurance
        }
        return category == "running" || blocks.contains(where: { $0.kind == .run }) ? .easyRun : .hybrid
    }

    static func scene(for entry: WorkoutTemplateCatalogEntry) -> TrainingScene {
        libraryScene(category: entry.category, title: entry.title, tags: entry.tags, blocks: entry.blocks)
    }

    static func scene(for workout: PlannedSession) -> TrainingScene {
        let blocks = workout.resolvedWorkoutBlocks
        let phrase = (
            workout.title + " " +
            (workout.sourcePlanSessionType ?? "") + " " +
            (workout.workoutCategory ?? "")
        ).lowercased()

        if matches(phrase, ["recovery", "rest", "mobility", "yoga", "restitusjon"]) {
            return .recovery
        }
        if workout.kind == .walking ||
           matches(phrase, ["walk", "walking", "gåtur"]) {
            return .walking
        }
        if matches(phrase, ["hill", "mountain", "trail", "bakke", "terreng"]) ||
           blocks.contains(where: {
               ($0.targetGradientPercent ?? 0) > 0 ||
               ($0.targetElevationGainMeters ?? 0) > 0
           }) {
            return .uphillRunning
        }
        if matches(phrase, ["hyrox", "hybrid", "functional"]) ||
           (blocks.contains(where: { $0.kind == .exercise }) &&
            blocks.contains(where: { $0.kind == .run })) {
            return .hybrid
        }
        if workout.kind == .strength ||
           blocks.contains(where: { $0.kind == .exercise }) ||
           workout.workoutCategory == "strength" {
            return .strength
        }
        if matches(phrase, ["interval", "sprint", "vo2", "vma", "4x4", "threshold"]) ||
           blocks.contains(where: { ($0.targetHeartRateZone ?? 0) >= 4 }) {
            return .stadiumIntervals
        }
        if matches(phrase, ["race", "competition", "10k", "5k", "marathon"]) {
            return .stadiumRace
        }
        if matches(phrase, ["long", "langtur", "endurance"]) ||
           (workout.targetDistanceKilometers ?? 0) >= 10 {
            return .trailEndurance
        }
        return .easyRun
    }

    /// A new editorial image activates as soon as the imageset is bundled.
    /// Existing shipped artwork remains a safe offline fallback during the
    /// transition, so no image request, blank tile or per-card image lookup.
    private static let resolvedAssets: [TrainingScene: String] = {
        let candidates: [(TrainingScene, String, String)] = [
            (.stadiumIntervals, "ATHLTHTrackIntervals", "GoalRunning"),
            (.stadiumRace, "ATHLTHTrackRace", "GoalProgress"),
            (.trailEndurance, "ATHLTHTrailEndurance", "GoalEndurance"),
            (.easyRun, "ATHLTHTrackTeam", "GoalEndurance"),
            (.uphillRunning, "ATHLTHHillRun", "GoalSprint"),
            (.strength, "ATHLTHStrengthTeam", "StrengthQuickHero"),
            (.hybrid, "ATHLTHHybridSled", "StrengthQuickHero"),
            (.recovery, "ATHLTHRecoveryWalk", "GoalRecovery"),
            (.walking, "ATHLTHRecoveryWalk", "GoalWalking"),
            (.cycling, "GoalEndurance", "GoalEndurance")
        ]
        return Dictionary(uniqueKeysWithValues: candidates.map {
            scene, newAsset, existingAsset in
            (scene, UIImage(named: newAsset) == nil ? existingAsset : newAsset)
        })
    }()

    static func asset(for scene: TrainingScene) -> String {
        resolvedAssets[scene] ?? "GoalRunning"
    }

    static func asset(for entry: TrainingPlanCatalogEntry) -> String {
        asset(for: scene(for: entry))
    }

    static func asset(for workout: PlannedSession) -> String {
        asset(for: scene(for: workout))
    }

    static func label(for workout: PlannedSession) -> String {
        switch scene(for: workout) {
        case .stadiumIntervals:
            return ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervaller")
        case .stadiumRace:
            return ATHLTHLocalization.choose(english: "Race day", norwegian: "Konkurranse")
        case .trailEndurance:
            return ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur")
        case .easyRun:
            return ATHLTHLocalization.choose(english: "Run", norwegian: "Løping")
        case .uphillRunning:
            return ATHLTHLocalization.choose(english: "Hills", norwegian: "Bakkeløp")
        case .strength:
            return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .hybrid:
            return "Hybrid"
        case .recovery:
            return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        case .walking:
            return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur")
        case .cycling:
            return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        }
    }

    private static func matches(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }
}


/// Reuse the plan cover palette and crop in every workout library layout.
struct ATHLTHWorkoutLibraryArtwork: View {
    let scene: ATHLTHPlanWorkoutArtwork.TrainingScene
    let symbol: String
    let grid: Bool

    var body: some View {
        GeometryReader { geometry in
            if scene != .cycling {
                Image(ATHLTHPlanWorkoutArtwork.asset(for: scene))
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            } else {
                Image(systemName: "bicycle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ATHLTHTheme.accentSoft)
            }
        }
        .frame(width: grid ? nil : 68, height: grid ? 72 : 68)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityHidden(true)
    }
}
