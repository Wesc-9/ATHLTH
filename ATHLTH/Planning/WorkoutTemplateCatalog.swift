import Foundation
import Supabase
import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Movement identity is stored separately from the existing run timeline
/// kind so old planned workouts and their playback remain compatible.
enum WorkoutCardioActivity: String, Codable, Hashable {
    case running
    case walking

    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Run", norwegian: "Løp")
        case .walking: return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
        }
    }
}

enum WorkoutTemplateBlockKind: String, Codable, CaseIterable, Hashable {
    case run
    case exercise
    case rest
    case note

    var title: String {
        switch self {
        case .run: return ATHLTHLocalization.choose(english: "Run", norwegian: "Løp")
        case .exercise: return ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse")
        case .rest: return ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause")
        case .note: return "Note"
        }
    }

    var systemImage: String {
        switch self {
        case .run: return "figure.run"
        case .exercise: return "dumbbell.fill"
        case .rest: return "pause.fill"
        case .note: return "text.alignleft"
        }
    }
}

/// Timed recovery and mobility activities reuse the existing non-strength
/// timeline block kind. This avoids misclassifying meditation as strength.
enum WorkoutWellnessKind: String, Codable, CaseIterable {
    case meditation, stretching, mobility, yoga

    var title: String {
        switch self {
        case .meditation: return ATHLTHLocalization.choose(english: "Meditation", norwegian: "Meditasjon")
        case .stretching: return ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøying")
        case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Mobilitet")
        case .yoga: return "Yoga"
        }
    }

    var symbol: String {
        switch self {
        case .meditation: return "sparkles"
        case .stretching: return "figure.flexibility"
        case .mobility: return "figure.cooldown"
        case .yoga: return "figure.yoga"
        }
    }

    var workoutKind: WorkoutKind {
        self == .meditation ? .recovery : .mobility
    }
}

/// Common phase taxonomy for running, strength, mobility and hybrid blocks.
enum WorkoutPhaseKind: String, Codable, CaseIterable, Identifiable {
    case warmup
    case main
    case recovery
    case cooldown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warmup: return ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming")
        case .main: return ATHLTHLocalization.choose(english: "Main set", norwegian: "Hoveddel")
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Pause")
        case .cooldown: return ATHLTHLocalization.choose(english: "Cool-down", norwegian: "Nedtrapping")
        }
    }

    var symbol: String {
        switch self {
        case .warmup: return "flame"
        case .main: return "figure.run"
        case .recovery: return "pause.circle"
        case .cooldown: return "wind"
        }
    }
}

/// Centralize the activity gate so the modern Studio, legacy quick add
/// and imported/edited plans cannot expose strength modes in cardio pages.
/// Explicit entry page for the block picker; Format never falls through
/// to the general activity and attachment menu.
enum ATHLTHBlockPickerPage: String {
    case all = "blockPicker"
    case formats = "blockPickerFormats"
    case intervalPresets = "blockPickerIntervalPresets"

    var formatsOnly: Bool { self != .all }
}

enum ATHLTHStrengthModeAvailability {
    static func canCreate(
        initialActivity: ATHLTHPlannedWorkoutType?,
        containsStrength: Bool
    ) -> Bool {
        initialActivity == .strength ||
            (initialActivity == nil && containsStrength)
    }

    /// Gate both picker visibility and the actual import action. Saved
    /// workouts must not bypass a running/walking/cycling editor's type.
    static func canImport(
        _ recipe: [WorkoutTemplateBlock],
        initialActivity: ATHLTHPlannedWorkoutType?,
        containsStrength: Bool
    ) -> Bool {
        !recipe.contains(where: { $0.groupKind?.isStrengthGroup == true }) ||
            canCreate(initialActivity: initialActivity,
                      containsStrength: containsStrength)
    }
}

enum WorkoutBlockGroupKind: String, Codable, Hashable {
    case superset
    case circuit
    case emom
    case amrap
    case dropSet = "dropset"
    case intervals

    var title: String {
        switch self {
        case .superset:
            return ATHLTHLocalization.choose(english: "Superset", norwegian: "Supersett")
        case .circuit:
            return ATHLTHLocalization.choose(english: "Circuit training", norwegian: "Sirkeltrening")
        case .emom: return "EMOM"
        case .amrap: return "AMRAP"
        case .dropSet:
            return ATHLTHLocalization.choose(english: "Drop set", norwegian: "Dropsett")
        case .intervals:
            return ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervaller")
        }
    }

    var symbol: String {
        switch self {
        case .superset: return "dumbbell.fill"
        case .circuit: return "arrow.triangle.2.circlepath"
        case .emom: return "clock.arrow.circlepath"
        case .amrap: return "timer"
        case .dropSet: return "arrow.down.right"
        case .intervals: return "repeat"
        }
    }

    /// Required strength stations before a group can be saved.
    /// Running intervals use their own independent validation.
    var minimumStrengthExercises: Int {
        switch self {
        case .superset: return 2
        case .circuit: return 3
        case .emom, .amrap: return 1
        case .dropSet: return 2
        case .intervals: return 0
        }
    }

    var isStrengthGroup: Bool { self != .intervals }
    var usesGroupClock: Bool { self == .emom || self == .amrap }
    var canInsertRoundPause: Bool { self == .superset || self == .circuit }
    var allowsAdditionalStations: Bool { self != .dropSet }
}

/// Editor defaults for a circuit: the pause is a real final group member,
/// not a separate exercise or an implicit station delay.
enum ATHLTHCircuitRoundRestPolicy {
    static let defaultSeconds: TimeInterval = 60

    static func normalized(_ source: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        var result = source
        let ids = Set(source.compactMap { $0.groupKind == .circuit ? $0.groupID : nil })
        for id in ids {
            guard let first = result.first(where: {
                $0.groupID == id && $0.groupKind == .circuit && !$0.isRestOrActiveRecovery
            }), let last = result.lastIndex(where: { $0.groupID == id }) else { continue }
            for index in result.indices where result[index].groupID == id &&
                result[index].restBetweenSetsSeconds != nil &&
                result[index].restBetweenSetsSeconds != 0 {
                result[index].restBetweenSetsSeconds = nil
            }
            if result[last].isRestOrActiveRecovery {
                if (result[last].durationSeconds ?? 0) <= 0 {
                    result[last].durationSeconds = defaultSeconds
                }
            } else {
                var rest = WorkoutTemplateBlock(
                    sequence: 0, kind: .rest,
                    title: ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
                    exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                    durationSeconds: defaultSeconds, targetWeightKilograms: nil,
                    loadNote: nil, notes: nil, phase: first.resolvedPhase
                )
                rest.groupID = id
                rest.groupKind = .circuit
                rest.groupRounds = first.groupRounds
                result.insert(rest, at: last + 1)
            }
        }
        guard result != source else { return source }
        return result.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
        }
    }
}

struct WorkoutTemplateBlock: Codable, Hashable, Identifiable {
    // Mutable only on an isolated value copy when normalizing a plan recipe.
    // Never reconstruct the block field-by-field: new metadata must survive.
    var sequence: Int
    var kind: WorkoutTemplateBlockKind
    var title: String
    var exerciseSlug: String?
    var distanceMeters: Double?
    /// Attached route when this run step represents a saved route.
    /// Optional for backwards compatibility with existing workout recipes.
    var routeID: UUID? = nil
    var repetitions: Int?
    var durationSeconds: TimeInterval?
    var targetWeightKilograms: Double?
    /// Machine setting, independent of kilograms and perceived effort.
    var targetResistanceLevel: Int? = nil
    var loadNote: String?
    var notes: String?
    /// Missing in historic templates; assume the main section except rests.
    var phase: WorkoutPhaseKind? = nil
    var targetPaceSecondsPerKilometer: Double? = nil
    /// Optional slower bound, in the same canonical unit as the exact target.
    var targetPaceMaxSecondsPerKilometer: Double? = nil
    /// Nil preserves historic automatic transition behavior.
    var manuallyAdvance: Bool? = nil
    var targetHeartRateZone: Int? = nil
    /// Optional extra measurement for this main test/exercise only.
    /// Nil retains the legacy workout format and behavior.
    var assessmentMethod: ATHLTHAssessmentMethod? = nil
    /// Optional scope for this measurement, saved with the anchored step.
    var assessmentScope: ATHLTHAssessmentScope? = nil
    /// Stable per-source-step key for selectively measured workout sections.
    /// Unlike editorDragID this MUST survive saving and reordering.
    var measurementStepID: UUID? = nil
    /// Persisted Ghost segment identity, unlike the editor-only drag token.
    var ghostSegmentID: UUID? = nil
    /// Workout-wide Ghost preferences anchored to the first persisted block.
    /// This survives both standalone and plan recipes without a new plan schema.
    var intervalGhostConfiguration: ATHLTHIntervalGhostPacer.WorkoutConfiguration? = nil
    /// Original intensity target from Zoned (which uses six heart-rate zones).
    /// This displays normalized ATHLTH Z1-Z5 ranges; original source is in JSON.
    var sourceIntensityZoneLabel: String? = nil
    var targetHeartRatePercentMin: Double? = nil
    var targetHeartRatePercentMax: Double? = nil
    // Explicit author-prescribed targets, never inferred from guidance prose.
    // Optional coding keys keep personal workouts from older builds readable.
    var targetVMAPercent: Double? = nil
    var targetIntensityType: String? = nil
    var targetElevationGainMeters: Double? = nil
    /// Outdoor hill grade; distinct from indoor treadmill inclination.
    var targetGradientPercent: Double? = nil
    var targetTerrainType: String? = nil
    /// Strength source may prescribe a range and reps-in-reserve, rather than
    /// only the minimum repetitions and a generic free-text instruction.
    var targetRepetitionsMaximum: Int? = nil
    var targetRepsInReserve: Int? = nil
    var targetMovementTempo: String? = nil
    /// Original GymCoach superset association. The engine does not yet
    /// guarantee set-by-set cycling for arbitrary source superset indices.
    var sourceSupersetGroupIndex: Int? = nil
    /// Mutually exclusive source race-load choices (e.g. PFT 6 kg / 4 kg).
    /// Never choose a single athlete's division or assign a personal weight.
    var sourceLoadAlternativesKilograms: [Double]? = nil
    /// Athlete-selected perceived intensity (RPE 1...10). Never a measured
    /// physiological reading; optional so historic templates still decode.
    var targetEffortRPE: Int? = nil
    /// Optional Spotify song for this exact effort, recovery or timed set.
    /// Never required for training and absent in all older saved workouts.
    var spotifyTrack: ATHLTHSpotifyIntervalTrack? = nil
    var spotifySetRestTrack: ATHLTHSpotifyIntervalTrack? = nil
    /// Planned treadmill gradient in percent: never treated as measured data.
    var treadmillInclinePercent: Double? = nil
    // Optional fields preserve compatibility with all existing saved workouts.
    var setCount: Int? = nil
    var restBetweenSetsSeconds: TimeInterval? = nil
    /// Per-set targets are stored with one parent exercise, not separate blocks.
    var individualSetTargets: [ATHLTHStrengthSetTarget]? = nil
    var groupID: UUID? = nil
    var groupKind: WorkoutBlockGroupKind? = nil
    var groupRounds: Int? = nil
    /// EMOM: seconds per station; AMRAP: total seconds.
    var groupClockSeconds: TimeInterval? = nil
    /// Expanded execution metadata; source groupID and groupKind remain
    /// untouched. All optional for backward-compatible saved workouts.
    var executionGroupKind: WorkoutBlockGroupKind? = nil
    var executionGroupID: UUID? = nil
    var executionRound: Int? = nil
    var executionTotalRounds: Int? = nil
    var executionGroupClockSeconds: TimeInterval? = nil
    var executionStationCount: Int? = nil
    /// Nil is an old running block. New walk blocks keep their real identity.
    var cardioActivity: WorkoutCardioActivity? = nil
    /// Nil remains outdoors for backward compatibility.
    var isIndoor: Bool? = nil
    /// Author-approved metadata can travel with a shared workout/plan.
    var exerciseSnapshot: ExerciseSnapshot? = nil
    /// Repetitions or seconds are per side. Nil lets the exercise decide.
    var isUnilateral: Bool? = nil
    /// Exact identifier for personal exercises; never infer two owners'
    /// exercises are equivalent merely from their displayed names.
    var exerciseID: UUID? = nil
    /// The reusable main-section exercise this step was inserted from.
    /// Kept distinct from single-movement exerciseID and exerciseSlug.
    /// Optional so every existing saved workout and Watch recipe still decodes.
    var compoundExerciseID: String? = nil
    var compoundExerciseFamilyID: String? = nil
    var compoundExerciseProtocolID: String? = nil
    /// Optional, so historic note blocks continue decoding unchanged.
    var wellnessKind: WorkoutWellnessKind? = nil
    var wellnessGuideID: String? = nil
    /// Non-running timed activities remain distinct from running metrics.
    var activityTag: String? = nil
    /// Ephemeral, stable identity for live drag ordering. Never persisted:
    /// old workout recipes decode unchanged and get fresh editor IDs.
    var editorDragID: UUID = UUID()

    // The drag token is an editor-only visual identity. It must not affect
    // recipe equality, hashing, undo, persisted plans or Codable round trips.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sequence == rhs.sequence &&
        lhs.kind == rhs.kind &&
        lhs.title == rhs.title &&
        lhs.exerciseSlug == rhs.exerciseSlug &&
        lhs.distanceMeters == rhs.distanceMeters &&
        lhs.routeID == rhs.routeID &&
        lhs.repetitions == rhs.repetitions &&
        lhs.durationSeconds == rhs.durationSeconds &&
        lhs.targetWeightKilograms == rhs.targetWeightKilograms &&
        lhs.targetResistanceLevel == rhs.targetResistanceLevel &&
        lhs.loadNote == rhs.loadNote &&
        lhs.notes == rhs.notes &&
        lhs.phase == rhs.phase &&
        lhs.targetPaceSecondsPerKilometer == rhs.targetPaceSecondsPerKilometer &&
        lhs.targetPaceMaxSecondsPerKilometer == rhs.targetPaceMaxSecondsPerKilometer &&
        lhs.manuallyAdvance == rhs.manuallyAdvance &&
        lhs.targetHeartRateZone == rhs.targetHeartRateZone &&
        lhs.assessmentMethod == rhs.assessmentMethod &&
        lhs.assessmentScope == rhs.assessmentScope &&
        lhs.measurementStepID == rhs.measurementStepID &&
        lhs.ghostSegmentID == rhs.ghostSegmentID &&
        lhs.intervalGhostConfiguration == rhs.intervalGhostConfiguration &&
        lhs.sourceIntensityZoneLabel == rhs.sourceIntensityZoneLabel &&
        lhs.targetHeartRatePercentMin == rhs.targetHeartRatePercentMin &&
        lhs.targetHeartRatePercentMax == rhs.targetHeartRatePercentMax &&
        lhs.targetVMAPercent == rhs.targetVMAPercent &&
        lhs.targetIntensityType == rhs.targetIntensityType &&
        lhs.targetElevationGainMeters == rhs.targetElevationGainMeters &&
        lhs.targetGradientPercent == rhs.targetGradientPercent &&
        lhs.targetTerrainType == rhs.targetTerrainType &&
        lhs.targetRepetitionsMaximum == rhs.targetRepetitionsMaximum &&
        lhs.targetRepsInReserve == rhs.targetRepsInReserve &&
        lhs.targetMovementTempo == rhs.targetMovementTempo &&
        lhs.sourceSupersetGroupIndex == rhs.sourceSupersetGroupIndex &&
        lhs.sourceLoadAlternativesKilograms == rhs.sourceLoadAlternativesKilograms &&
        lhs.targetEffortRPE == rhs.targetEffortRPE &&
        lhs.spotifyTrack == rhs.spotifyTrack &&
        lhs.spotifySetRestTrack == rhs.spotifySetRestTrack &&
        lhs.treadmillInclinePercent == rhs.treadmillInclinePercent &&
        lhs.setCount == rhs.setCount &&
        lhs.restBetweenSetsSeconds == rhs.restBetweenSetsSeconds &&
        lhs.individualSetTargets == rhs.individualSetTargets &&
        lhs.groupID == rhs.groupID &&
        lhs.groupKind == rhs.groupKind &&
        lhs.groupRounds == rhs.groupRounds &&
        lhs.groupClockSeconds == rhs.groupClockSeconds &&
        lhs.executionGroupKind == rhs.executionGroupKind &&
        lhs.executionGroupID == rhs.executionGroupID &&
        lhs.executionRound == rhs.executionRound &&
        lhs.executionTotalRounds == rhs.executionTotalRounds &&
        lhs.executionGroupClockSeconds == rhs.executionGroupClockSeconds &&
        lhs.executionStationCount == rhs.executionStationCount &&
        lhs.cardioActivity == rhs.cardioActivity &&
        lhs.isIndoor == rhs.isIndoor &&
        lhs.exerciseSnapshot == rhs.exerciseSnapshot &&
        lhs.isUnilateral == rhs.isUnilateral &&
        lhs.exerciseID == rhs.exerciseID &&
        lhs.compoundExerciseID == rhs.compoundExerciseID &&
        lhs.compoundExerciseFamilyID == rhs.compoundExerciseFamilyID &&
        lhs.compoundExerciseProtocolID == rhs.compoundExerciseProtocolID &&
        lhs.wellnessKind == rhs.wellnessKind &&
        lhs.wellnessGuideID == rhs.wellnessGuideID &&
        lhs.activityTag == rhs.activityTag
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(sequence)
        hasher.combine(kind)
        hasher.combine(title)
        hasher.combine(exerciseSlug)
        hasher.combine(distanceMeters)
        hasher.combine(routeID)
        hasher.combine(repetitions)
        hasher.combine(durationSeconds)
        hasher.combine(targetWeightKilograms)
        hasher.combine(targetResistanceLevel)
        hasher.combine(loadNote)
        hasher.combine(notes)
        hasher.combine(phase)
        hasher.combine(targetPaceSecondsPerKilometer)
        hasher.combine(targetPaceMaxSecondsPerKilometer)
        hasher.combine(manuallyAdvance)
        hasher.combine(targetHeartRateZone)
        hasher.combine(assessmentMethod)
        hasher.combine(assessmentScope)
        hasher.combine(measurementStepID)
        hasher.combine(ghostSegmentID)
        hasher.combine(intervalGhostConfiguration)
        hasher.combine(sourceIntensityZoneLabel)
        hasher.combine(targetHeartRatePercentMin)
        hasher.combine(targetHeartRatePercentMax)
        hasher.combine(targetVMAPercent)
        hasher.combine(targetIntensityType)
        hasher.combine(targetElevationGainMeters)
        hasher.combine(targetGradientPercent)
        hasher.combine(targetTerrainType)
        hasher.combine(targetRepetitionsMaximum)
        hasher.combine(targetRepsInReserve)
        hasher.combine(targetMovementTempo)
        hasher.combine(sourceSupersetGroupIndex)
        hasher.combine(sourceLoadAlternativesKilograms)
        hasher.combine(targetEffortRPE)
        hasher.combine(spotifyTrack)
        hasher.combine(spotifySetRestTrack)
        hasher.combine(treadmillInclinePercent)
        hasher.combine(setCount)
        hasher.combine(restBetweenSetsSeconds)
        hasher.combine(individualSetTargets)
        hasher.combine(groupID)
        hasher.combine(groupKind)
        hasher.combine(groupRounds)
        hasher.combine(groupClockSeconds)
        hasher.combine(executionGroupKind)
        hasher.combine(executionGroupID)
        hasher.combine(executionRound)
        hasher.combine(executionTotalRounds)
        hasher.combine(executionGroupClockSeconds)
        hasher.combine(executionStationCount)
        hasher.combine(cardioActivity)
        hasher.combine(isIndoor)
        hasher.combine(exerciseSnapshot)
        hasher.combine(isUnilateral)
        hasher.combine(exerciseID)
        hasher.combine(compoundExerciseID)
        hasher.combine(compoundExerciseFamilyID)
        hasher.combine(compoundExerciseProtocolID)
        hasher.combine(wellnessKind)
        hasher.combine(wellnessGuideID)
        hasher.combine(activityTag)
    }

    var resolvedPhase: WorkoutPhaseKind {
        phase ?? (kind == .rest ? .recovery : .main)
    }

    /// Repetitions or seconds are counted for each side.
    var isPerSide: Bool {
        kind == .exercise && distanceMeters == nil && ATHLTHOneSidedExercise.resolve(
            explicit: isUnilateral ?? exerciseSnapshot?.isUnilateral,
            names: [title, exerciseSlug, exerciseSnapshot?.name],
            notes: notes
        )
    }

    var id: String {
        "\(sequence)|\(kind.rawValue)|\(title)"
    }

    enum CodingKeys: String, CodingKey {
        case sequence
        case kind
        case title
        case exerciseSlug = "exercise_slug"
        case distanceMeters = "distance_meters"
        case routeID = "route_id"
        case repetitions
        case durationSeconds = "duration_seconds"
        case targetWeightKilograms = "target_weight_kg"
        case targetResistanceLevel = "target_resistance_level"
        case loadNote = "load_note"
        case notes
        case phase
        case targetPaceSecondsPerKilometer = "target_pace_seconds_per_km"
        case targetPaceMaxSecondsPerKilometer = "target_pace_max_seconds_per_km"
        case manuallyAdvance = "manually_advance"
        case targetHeartRateZone = "target_hr_zone"
        case assessmentMethod = "assessment_method"
        case assessmentScope = "assessment_scope"
        case measurementStepID = "measurement_step_id"
        case ghostSegmentID = "ghost_segment_id"
        case intervalGhostConfiguration = "interval_ghost_configuration"
        case sourceIntensityZoneLabel = "source_intensity_zone"
        case targetHeartRatePercentMin = "target_hr_percent_min"
        case targetHeartRatePercentMax = "target_hr_percent_max"
        case targetVMAPercent = "target_vma_percent"
        case targetIntensityType = "target_intensity_type"
        case targetElevationGainMeters = "target_elevation_gain_m"
        case targetGradientPercent = "target_gradient_percent"
        case targetTerrainType = "target_terrain_type"
        case targetRepetitionsMaximum = "target_repetitions_max"
        case targetRepsInReserve = "target_reps_in_reserve"
        case targetMovementTempo = "target_movement_tempo"
        case sourceSupersetGroupIndex = "source_superset_group_index"
        case sourceLoadAlternativesKilograms = "source_load_alternatives_kg"
        case targetEffortRPE = "target_effort_rpe"
        case spotifyTrack = "spotify_step_track"
        case spotifySetRestTrack = "spotify_set_rest_track"
        case treadmillInclinePercent = "treadmill_incline_percent"
        case setCount = "set_count"
        case restBetweenSetsSeconds = "rest_between_sets_seconds"
        case individualSetTargets = "individual_set_targets"
        case groupID = "group_id"
        case groupKind = "group_kind"
        case groupRounds = "group_rounds"
        case groupClockSeconds = "group_clock_seconds"
        case executionGroupKind = "execution_group_kind"
        case executionGroupID = "execution_group_id"
        case executionRound = "execution_round"
        case executionTotalRounds = "execution_total_rounds"
        case executionGroupClockSeconds = "execution_group_clock_seconds"
        case executionStationCount = "execution_station_count"
        case cardioActivity = "cardio_activity"
        case isIndoor = "is_indoor"
        case exerciseSnapshot = "exercise_snapshot"
        case isUnilateral = "is_unilateral"
        case exerciseID = "exercise_id"
        case compoundExerciseID = "compound_exercise_id"
        case compoundExerciseFamilyID = "compound_exercise_family_id"
        case compoundExerciseProtocolID = "compound_exercise_protocol_id"
        case wellnessKind = "wellness_kind"
        case wellnessGuideID = "wellness_guide_id"
        case activityTag = "activity_tag"
    }

    /// Written after repetitions or time, for example "8 reps per side".
    var perSideSuffix: String {
        isPerSide ? " " + ATHLTHOneSidedExercise.perSideSuffix : ""
    }

    var targetText: String? {
        var parts: [String] = []

        if let distanceMeters, distanceMeters > 0 {
            if distanceMeters >= 1_000 {
                let kilometers = distanceMeters / 1_000
                if kilometers.rounded() == kilometers {
                    parts.append("\(Int(kilometers)) km")
                } else {
                    parts.append(
                        String(format: "%.1f km", kilometers)
                    )
                }
            } else {
                parts.append("\(Int(distanceMeters.rounded())) m")
            }
        }

        if let setCount, setCount > 1, kind == .exercise {
            parts.append(ATHLTHLocalization.choose(english: "\(setCount) sets", norwegian: "\(setCount) sett"))
        }
        if let repetitions, repetitions > 0 {
            if let upper = targetRepetitionsMaximum, upper > repetitions {
                parts.append("\(repetitions)–\(upper) reps" + perSideSuffix)
            } else {
                parts.append("\(repetitions) reps" + perSideSuffix)
            }
        }

        if let durationSeconds, durationSeconds > 0 {
            let minutes = Int(durationSeconds) / 60
            let seconds = Int(durationSeconds) % 60
            if minutes > 0 && seconds > 0 {
                parts.append("\(minutes)m \(seconds)s" + perSideSuffix)
            } else if minutes > 0 {
                parts.append("\(minutes) min" + perSideSuffix)
            } else {
                parts.append("\(seconds) " + ATHLTHLocalization.choose(
                    english: "sec", norwegian: "sek"
                ) + perSideSuffix)
            }
        }

        if let targetResistanceLevel {
            parts.append(ATHLTHLocalization.choose(english: "Resistance", norwegian: "Motstand") + " \(targetResistanceLevel)/10")
        }
        if let targetWeightKilograms,
           targetWeightKilograms >= 0 {
            parts.append(
                String(
                    format: "%.1f kg",
                    targetWeightKilograms
                )
            )
        }

        if let targetPaceSecondsPerKilometer,
           targetPaceSecondsPerKilometer > 0 {
            let seconds = Int(targetPaceSecondsPerKilometer.rounded())
            parts.append(String(format: "%d:%02d/km", seconds / 60, seconds % 60))
        }

        if let zoneLabel = sourceIntensityZoneLabel,
           let lo = targetHeartRatePercentMin,
           let hi = targetHeartRatePercentMax {
            let label = ATHLTHLocalization.choose(
                english: "HR zone", norwegian: "Pulssone"
            )
            parts.append("\(label) \(zoneLabel) · \(Int(lo))–\(Int(hi)) % " +
                ATHLTHLocalization.choose(english: "max HR", norwegian: "makspuls"))
        } else if let targetHeartRateZone, (1...5).contains(targetHeartRateZone) {
            parts.append(ATHLTHLocalization.choose(
                english: "HR zone Z\(targetHeartRateZone)",
                norwegian: "Pulssone Z\(targetHeartRateZone)"
            ))
        }
        // Include the athlete's planned perceived effort in the timeline.
        // It is stored independently of the HR target and is not measured data.
        if let targetEffortRPE, (1...10).contains(targetEffortRPE) {
            parts.append("RPE \(targetEffortRPE)/10")
        }
        if let targetRepsInReserve, (0...10).contains(targetRepsInReserve) {
            parts.append("RIR \(targetRepsInReserve)")
        }
        if let targetVMAPercent, targetVMAPercent.isFinite {
            parts.append("\(Int(targetVMAPercent.rounded())) % VMA")
        }
        if let targetGradientPercent, targetGradientPercent.isFinite {
            parts.append(String(format: ATHLTHLocalization.choose(english: "%.1f %% incline", norwegian: "%.1f %% stigning"), targetGradientPercent))
        }
        if let targetIntensityType, !targetIntensityType.isEmpty {
            parts.append(targetIntensityType)
        }
        if let targetTerrainType, !targetTerrainType.isEmpty {
            parts.append(ATHLTHZonedLocalization.text(targetTerrainType))
        }
        if let stairs = ATHLTHRunningLibraryExerciseAdapter.stairText(self) {
            parts.append(stairs)
        } else if let targetElevationGainMeters, targetElevationGainMeters.isFinite {
            parts.append("\(Int(targetElevationGainMeters.rounded())) " +
                ATHLTHLocalization.choose(english: "m elevation", norwegian: "hm"))
        }
        if let targetMovementTempo, !targetMovementTempo.isEmpty {
            parts.append("Tempo \(targetMovementTempo)")
        }
        if let options = sourceLoadAlternativesKilograms, !options.isEmpty {
            parts.append(options.map {
                String(format: "%g kg", $0)
            }.joined(separator: " / "))
        }
        if isIndoor == true, let treadmillInclinePercent,
           treadmillInclinePercent.isFinite,
           (0...20).contains(treadmillInclinePercent),
           treadmillInclinePercent > 0 || ATHLTHRunningLibraryExerciseAdapter.supportsIncline(self) {
            parts.append(String(format: ATHLTHLocalization.choose(english: "%.1f %% incline", norwegian: "%.1f %% stigning"), treadmillInclinePercent))
        }

        if let loadNote,
           !loadNote.trimmingCharacters(
                in: .whitespacesAndNewlines
           ).isEmpty {
            parts.append(loadNote)
        }

        return parts.isEmpty
            ? nil
            : parts.joined(separator: " · ")
    }
}

/// Converts a compact editor recipe to the actual ordered steps the structured
/// session player completes. Old recipes with no new metadata remain unchanged.
/// Rounds are expanded per group, whereas stand-alone exercises repeat by set.
/// Explicit rest blocks inside groups are respected; stand-alone sets insert
/// recovery only *between* sets, never after the final set.
extension Array where Element == WorkoutTemplateBlock {
    static var executionLimitMessage: String {
        ATHLTHLocalization.choose(
            english: "This workout exceeds 1,000 steps including rests. Reduce the number of sets or rounds.",
            norwegian: "Økten har over 1 000 steg med pauser. Reduser antall sett eller runder."
        )
    }

    var exceedsExecutionLimit: Bool { executionStepCount > 1_000 }

    /// The UI needs only a count, not a second copy of all expanded blocks.
    /// Return 1,001 for overflow, matching the admission ceiling.
    var executionStepCount: Int {
        // Count the canonical execution sequence without allocating or copying
        // exercise snapshots on every editor redraw. Match expandedSteps.
        var cursor = 0
        var total = 0
        while cursor < count {
            let current = self[cursor]
            if let groupID = current.groupID, let kind = current.groupKind {
                let start = cursor
                while cursor < count && self[cursor].groupID == groupID { cursor += 1 }
                let maximum = kind == .intervals ? ATHLTHIntervalRecipeEditing.maximumRounds : 20
                let rounds = Swift.min(Swift.max(current.groupRounds ?? 1, 1), maximum)
                let skipsFinal = self[cursor - 1].isRestOrActiveRecovery &&
                    (rounds > 1 || kind == .circuit || kind == .superset)
                total += (cursor - start) * rounds - (skipsFinal ? 1 : 0)
            } else {
                cursor += 1
                let sets = current.kind == .exercise ? Swift.min(Swift.max(current.setCount ?? 1, 1), 20) : 1
                total += sets + ((current.restBetweenSetsSeconds ?? 0) > 0 ? sets - 1 : 0)
            }
            if total > 1_000 { return 1_001 }
        }
        return total
    }

    func expandedForExecution() -> [WorkoutTemplateBlock] {
        expandedSteps(limit: 1_000)
    }

    private func expandedSteps(limit: Int) -> [WorkoutTemplateBlock] {
        var output: [WorkoutTemplateBlock] = []
        var cursor = 0

        func append(_ source: WorkoutTemplateBlock, title: String? = nil,
                    strengthSet: ATHLTHStrengthSetTarget? = nil,
                    origin: WorkoutTemplateBlock? = nil,
                    round: Int? = nil, totalRounds: Int? = nil,
                    stationCount: Int? = nil) {
            guard output.count < limit else { return }
            var item = WorkoutTemplateBlock(
                sequence: output.count + 1,
                kind: source.kind,
                title: title ?? source.title,
                exerciseSlug: source.exerciseSlug,
                distanceMeters: source.distanceMeters,
                repetitions: source.repetitions,
                durationSeconds: source.durationSeconds,
                targetWeightKilograms: source.targetWeightKilograms,
                loadNote: source.loadNote,
                notes: source.notes,
                phase: source.phase,
                targetPaceSecondsPerKilometer: source.targetPaceSecondsPerKilometer,
                targetHeartRateZone: source.targetHeartRateZone,
                cardioActivity: source.cardioActivity,
                isIndoor: source.isIndoor
            )
            // Preserve the authored pace range and manual transition policy
            // for every expanded effort/recovery, including repeated rounds.
            item.targetPaceMaxSecondsPerKilometer = source.targetPaceMaxSecondsPerKilometer
            item.manuallyAdvance = source.manuallyAdvance
            item.routeID = source.routeID
            item.targetResistanceLevel = source.targetResistanceLevel
            if let strengthSet {
                item.repetitions = strengthSet.repetitions ?? source.repetitions
                item.targetWeightKilograms = strengthSet.weightKilograms ?? source.targetWeightKilograms
            }
            item.assessmentMethod = ATHLTHAssessmentMethod.normalized(
                source.assessmentMethod, for: item
            )
            item.assessmentScope = source.assessmentScope
            item.measurementStepID = source.measurementStepID
            item.ghostSegmentID = source.ghostSegmentID
            item.intervalGhostConfiguration = source.intervalGhostConfiguration
            item.exerciseID = source.exerciseID
            item.exerciseSnapshot = source.exerciseSnapshot
            item.wellnessKind = source.wellnessKind
            item.wellnessGuideID = source.wellnessGuideID
            item.activityTag = source.activityTag
            item.treadmillInclinePercent = source.treadmillInclinePercent
            item.targetEffortRPE = source.targetEffortRPE
            item.spotifyTrack = source.spotifyTrack
            item.sourceIntensityZoneLabel = source.sourceIntensityZoneLabel
            item.targetHeartRatePercentMin = source.targetHeartRatePercentMin
            item.targetHeartRatePercentMax = source.targetHeartRatePercentMax
            item.targetVMAPercent = source.targetVMAPercent
            item.targetIntensityType = source.targetIntensityType
            item.targetElevationGainMeters = source.targetElevationGainMeters
            item.targetGradientPercent = source.targetGradientPercent
            item.targetTerrainType = source.targetTerrainType
            item.targetRepetitionsMaximum = source.targetRepetitionsMaximum
            item.targetRepsInReserve = source.targetRepsInReserve
            item.targetMovementTempo = source.targetMovementTempo
            item.sourceSupersetGroupIndex = source.sourceSupersetGroupIndex
            item.sourceLoadAlternativesKilograms = source.sourceLoadAlternativesKilograms
            // Already-expanded rows can be inspected by the same estimator.
            // Keep their clock identity rather than counting EMOM/AMRAP as
            // ordinary repetitions when an overview expands them again.
            item.executionGroupKind = source.executionGroupKind
            item.executionGroupID = source.executionGroupID
            item.executionRound = source.executionRound
            item.executionTotalRounds = source.executionTotalRounds
            item.executionGroupClockSeconds = source.executionGroupClockSeconds
            item.executionStationCount = source.executionStationCount
            if let origin {
                item.executionGroupKind = origin.groupKind
                item.executionGroupID = origin.groupID
                item.executionRound = round
                item.executionTotalRounds = totalRounds
                item.executionGroupClockSeconds = origin.groupClockSeconds
                item.executionStationCount = stationCount
            }
            output.append(item)
        }

        while cursor < count && output.count < limit {
            let current = self[cursor]
            if let groupID = current.groupID, current.groupKind != nil {
                let start = cursor
                while cursor < count && self[cursor].groupID == groupID {
                    cursor += 1
                }
                let members = Array(self[start..<cursor])
                let maximum = current.groupKind == .intervals ? ATHLTHIntervalRecipeEditing.maximumRounds : 20
                let rounds = Swift.min(Swift.max(current.groupRounds ?? 1, 1), maximum)
                let stationCount = members.filter { $0.kind == .exercise }.count
                for round in 1...rounds {
                    for (position, member) in members.enumerated() {
                        if output.count == limit { return output }
                        // A recovery at the end of an interval group is a
                        // between-round break, not a mandatory final pause.
                        if round == rounds && position == members.count - 1
                            && member.isRestOrActiveRecovery &&
                            (rounds > 1 || current.groupKind == .circuit || current.groupKind == .superset) {
                            // A circuit's pause is between rounds only,
                            // including when the athlete selects one round.
                            continue
                        }
                        append(member, title: rounds > 1
                            ? "\(member.title) · \(round)/\(rounds)"
                            : member.title,
                            origin: current, round: round,
                            totalRounds: rounds, stationCount: stationCount)
                    }
                }
            } else {
                cursor += 1
                let sets = current.kind == .exercise
                    ? Swift.min(Swift.max(current.setCount ?? 1, 1), 20) : 1
                for set in 1...sets {
                    let target = current.individualSetTargets.flatMap { targets in
                        targets.indices.contains(set - 1) ? targets[set - 1] : nil
                    }
                    append(current, title: sets > 1
                        ? "\(current.title) · \(set)/\(sets)"
                        : current.title, strengthSet: target)
                    if set < sets,
                       let rest = current.restBetweenSetsSeconds,
                       rest > 0 {
                        var restBlock = WorkoutTemplateBlock(
                            sequence: 0,
                            kind: .rest,
                            title: ATHLTHLocalization.choose(
                                english: "Between sets", norwegian: "Mellom sett"),
                            exerciseSlug: nil,
                            distanceMeters: nil,
                            repetitions: nil,
                            durationSeconds: rest,
                            targetWeightKilograms: nil,
                            loadNote: nil,
                            notes: nil,
                            phase: .recovery
                        )
                        restBlock.spotifyTrack = current.spotifySetRestTrack
                        append(restBlock)
                    }
                }
            }
        }
        return output
    }
}


enum ATHLTHActiveRecovery {
    /// The same timer and interval group survive switching passive/active.
    static func convert(_ source: WorkoutTemplateBlock, active: Bool) -> WorkoutTemplateBlock {
        if active && source.isActiveRecovery { return source }
        var block = source
        if active {
            block.kind = .run
            block.title = ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause")
            block.activityTag = "active_recovery"
            block.cardioActivity = .walking
            block.exerciseSlug = "walking"
            block.exerciseID = nil
            block.exerciseSnapshot = nil
            block.treadmillInclinePercent = nil
            block.targetPaceMaxSecondsPerKilometer = nil
            block.durationSeconds = block.durationSeconds ?? 60
            block.distanceMeters = nil
            block.targetPaceSecondsPerKilometer = nil
            block.targetHeartRateZone = block.targetHeartRateZone ?? 1
            block.sourceIntensityZoneLabel = nil
            block.targetHeartRatePercentMin = nil
            block.targetHeartRatePercentMax = nil
            // An explicit section is independent of the activity type.
            // A legacy unassigned standalone pause still defaults to recovery.
            if block.groupID == nil { block.phase = source.resolvedPhase }
        } else {
            block.kind = .rest
            block.title = ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause")
            block.activityTag = nil
            block.routeID = nil
            block.cardioActivity = nil
            block.exerciseSlug = nil
            block.exerciseID = nil
            block.exerciseSnapshot = nil
            block.treadmillInclinePercent = nil
            block.isIndoor = nil
            block.targetPaceMaxSecondsPerKilometer = nil
            block.distanceMeters = nil
            block.targetPaceSecondsPerKilometer = nil
            block.targetHeartRateZone = nil
            block.targetEffortRPE = nil
            block.sourceIntensityZoneLabel = nil
            block.targetHeartRatePercentMin = nil
            block.targetHeartRatePercentMax = nil
            block.durationSeconds = block.durationSeconds ?? 60
        }
        return block
    }
}

extension WorkoutTemplateBlock {
    var isActiveRecovery: Bool { kind == .run && activityTag == "active_recovery" }
    var isRestOrActiveRecovery: Bool { kind == .rest || isActiveRecovery }
}

struct WorkoutTemplateCatalogEntry: Identifiable, Codable, Hashable {
    let id: UUID
    let slug: String
    let title: String
    let summary: String
    let category: String
    let difficulty: String
    let estimatedDurationMinutes: Int?
    let tags: [String]
    let sourceLabel: String?
    let sourceURL: String?
    private(set) var blocks: [WorkoutTemplateBlock]
    let sortOrder: Int

    func withCardioReferences() -> Self {
        var copy = self
        copy.blocks = ATHLTHCardioRecipePolicy.normalized(blocks)
        return copy
    }

    enum CodingKeys: String, CodingKey {
        case id
        case slug
        case title
        case summary
        case category
        case difficulty
        case estimatedDurationMinutes =
            "estimated_duration_minutes"
        case tags
        case sourceLabel = "source_label"
        case sourceURL = "source_url"
        case blocks
        case sortOrder = "sort_order"
    }

    var categoryTitle: String {
        category
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }

    // Display localization must not change the canonical catalog category,
    // which is also used for matching, source filters and saved workouts.
    var localizedCategoryTitle: String {
        ATHLTHWorkoutLibraryCategoryLabel.title(categoryTitle)
    }

    var workoutKind: WorkoutKind {
        switch category {
        case "running":
            return .running
        case "walking":
            return .walking
        case "strength":
            return .strength
        case "mobility":
            return .mobility
        case "recovery":
            return .recovery
        default:
            return .custom
        }
    }

    var systemImage: String {
        switch category {
        case "running":
            return "figure.run"
        case "strength":
            return "dumbbell.fill"
        case "mobility":
            return "figure.flexibility"
        case "recovery":
            return "leaf.fill"
        case "hybrid":
            return "figure.run.square.stack.fill"
        default:
            return "square.stack.3d.up.fill"
        }
    }

    func plannedSession(useOriginalID: Bool = false) -> PlannedSession {
        var result = PlannedSession(
            id: useOriginalID ? id : UUID(),
            title: title,
            kind: workoutKind,
            scheduledStart: nil,
            durationMinutes: estimatedDurationMinutes,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: summary
        )

        result.workoutTemplateID = id
        result.workoutBlocks = blocks.recoveringLegacyStructuredTargets()
        result.workoutCategory = category
        return result
    }
}

extension WorkoutTemplateCatalogEntry {
    /// A single offline baseline used everywhere, even without connectivity.
    static let bundledCatalog: [WorkoutTemplateCatalogEntry] =
        (fallbackCatalog + ATHLTHCuratedStrengthWorkouts.entries +
        ATHLTHPremiumStrengthSessions.entries +
        ATHLTHZonedPlanLibrary.workoutCatalogEntries +
        ATHLTHGymCoachStrengthLibrary.workoutCatalogEntries +
        ATHLTHRecoveryRecipe.catalogEntries).map { $0.withCardioReferences() }
}

@MainActor
final class WorkoutTemplateCatalogStore: ObservableObject {
    /// Only published/offline public recipes are shared, never personal
    /// workouts, favorites or navigation. Reopening the library preserves the
    /// ready-to-use catalog and normalized search index.
    static let shared = WorkoutTemplateCatalogStore()

    @Published private(set) var entries: [WorkoutTemplateCatalogEntry]
    private let offlineEntries: [WorkoutTemplateCatalogEntry]
    @Published private(set) var isLoading = false
    /// Whether the catalogue contains live published data rather than the
    /// bundled HYROX-only fallback. Used by general Train suggestions.
    @Published private(set) var hasPublishedCatalog = false
    @Published private(set) var errorMessage: String?

    private let client: SupabaseClient
    private var loadedRemote = false
    private var lastRemoteRefreshSucceededAt: Date?
    private var lastRemoteRefreshAttemptAt: Date?
    /// A refreshed catalog invalidates view-local result snapshots.
    private(set) var contentRevision = 0
    /// Normalize a recipe only for its first non-empty search. Reuse that
    /// immutable index while typing; invalidate when published rows refresh.
    private var searchIndex: [UUID: ATHLTHWorkoutSearch.Index] = [:]
    private var distanceLabels: [UUID: String] = [:]

    func libraryDistanceLabel(_ entry: WorkoutTemplateCatalogEntry) -> String? {
        guard entry.category == "running" || entry.category == "walking" else { return nil }
        if let cached = distanceLabels[entry.id] { return cached }
        let label = ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: entry.category, blocks: entry.blocks)
        distanceLabels[entry.id] = label
        return label
    }

    func matchesSearch(
        _ entry: WorkoutTemplateCatalogEntry, normalizedNeedle: String
    ) -> Bool {
        guard !normalizedNeedle.isEmpty else { return true }
        let indexed: ATHLTHWorkoutSearch.Index
        if let cached = searchIndex[entry.id] {
            indexed = cached
        } else {
            let created = ATHLTHWorkoutSearch.makeIndex(texts: [
                entry.title, entry.summary, entry.categoryTitle,
                entry.tags.joined(separator: " ")
            ])
            searchIndex[entry.id] = created
            indexed = created
        }
        return ATHLTHWorkoutSearch.matches(
            normalizedNeedle: normalizedNeedle, index: indexed
        )
    }

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
        let baseline = WorkoutTemplateCatalogEntry.bundledCatalog
        self.offlineEntries = baseline
        self.entries = baseline
    }

    func refresh(force: Bool = false) async {
        // Reuse published data across visits but pick up new publications
        // periodically. Explicit pull-to-refresh still forces a new fetch.
        if !force, loadedRemote,
           let lastRemoteRefreshSucceededAt,
           Date().timeIntervalSince(lastRemoteRefreshSucceededAt) < 15 * 60 {
            return
        }
        guard !isLoading else { return }

        // The Train Today view is recreated when switching Plan/Today.
        // If the catalog endpoint is unavailable, do not retry the same
        // network request on every tab switch: offline entries remain ready.
        if !force,
           let lastRemoteRefreshAttemptAt,
           Date().timeIntervalSince(lastRemoteRefreshAttemptAt) < 90 {
            return
        }
        lastRemoteRefreshAttemptAt = Date()

        isLoading = true
        defer { isLoading = false }

        do {
            let remote: [WorkoutTemplateCatalogEntry] =
                try await client
                    .from("workout_template_catalog")
                    .select(
                        "id,slug,title,summary,category,difficulty,estimated_duration_minutes,tags,source_label,source_url,blocks,sort_order"
                    )
                    .eq("is_published", value: true)
                    .order("sort_order", ascending: true)
                    .execute()
                    .value

            // Remote and built-in exercises should complement one another.
            // Replace identical slugs with their published version, but do
            // not hide offline running/strength recommendations when online.
            let publishedSlugs = Set(remote.map(\.slug))
            let localOnly = offlineEntries
                .filter { !publishedSlugs.contains($0.slug) }
            searchIndex.removeAll(keepingCapacity: true)
            distanceLabels.removeAll(keepingCapacity: true)
            contentRevision &+= 1
            entries = (remote.map { $0.withCardioReferences() } + localOnly).sorted {
                $0.sortOrder == $1.sortOrder
                    ? $0.title < $1.title : $0.sortOrder < $1.sortOrder
            }
            loadedRemote = true
            lastRemoteRefreshSucceededAt = Date()
            hasPublishedCatalog = !remote.isEmpty
            errorMessage = nil
        } catch {
            // The full offline collection remains available on network errors.
            if !hasPublishedCatalog {
                entries = offlineEntries
            }
            errorMessage = error.localizedDescription
        }
    }
}

/// Shared bilingual, spacing-tolerant workout search. Original titles are never modified.
enum ATHLTHWorkoutSearch {
    static func normalized(_ value: String) -> String {
        let folded = value.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "nb_NO")
        ).replacingOccurrences(
            of: #"(?<=[0-9])\s*[x×]\s*(?=[0-9])"#,
            with: "x", options: .regularExpression
        )
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    struct Index: Sendable {
        let texts: [String]
        let compactTexts: [String]
    }

    static func makeIndex(texts: [String]) -> Index {
        var normalizedTexts = texts.map(normalized)
        if normalizedTexts.contains(where: { $0.contains("4x4") }) {
            normalizedTexts += [
                "4x4 intervals", "4x4 interval run", "4x4 intervaller",
                "norwegian 4x4", "norwegian 4x4 intervals",
                "4x4 training", "4x4 running"
            ]
        }
        return Index(
            texts: normalizedTexts,
            compactTexts: normalizedTexts.map {
                $0.replacingOccurrences(of: " ", with: "")
            }
        )
    }

    static func matches(normalizedNeedle: String, index: Index) -> Bool {
        guard !normalizedNeedle.isEmpty else { return true }
        if index.texts.contains(where: { $0.contains(normalizedNeedle) }) {
            return true
        }
        let compact = normalizedNeedle.replacingOccurrences(of: " ", with: "")
        return index.compactTexts.contains { $0.contains(compact) }
    }

    static func matches(_ query: String, texts: [String]) -> Bool {
        let needle = normalized(query)
        guard !needle.isEmpty else { return true }
        return matches(normalizedNeedle: needle, index: makeIndex(texts: texts))
    }
}

/// Reuse the existing complete workout library when choosing a planned session.
/// Both Home calendar and Community select an independent editable session.
struct PlanWorkoutPickerView: View {
    let onSelect: (PlannedSession) -> Void

    var body: some View {
        NavigationStack {
            ATHLTHUnifiedWorkoutsLibraryView(onSelectPlanned: onSelect)
        }
    }
}

/// A–Å navigation across the complete filtered workout result, without
/// materializing more than one 50-row page at a time.
enum ATHLTHWorkoutAlphabetPage {
    struct Index {
        private(set) var targets: [String: UUID] = [:]
        private(set) var offsets: [UUID: Int] = [:]

        mutating func register(title: String, id: UUID, offset: Int) {
            let letter = ATHLTHExerciseAlphabet.letter(for: title)
            guard targets[letter] == nil else { return }
            targets[letter] = id
            offsets[id] = offset
        }

        func startIndex(for id: UUID) -> Int? { offsets[id] }
    }

    /// A group occupies [offset, offset + count) in the combined result.
    /// Return the indices local to that group which intersect the visible page.
    static func range(
        startIndex: Int,
        limit: Int,
        offset: Int,
        count: Int
    ) -> Range<Int> {
        let lower = min(count, max(0, startIndex - offset))
        let upper = min(count, max(lower, startIndex + max(0, limit) - offset))
        return lower..<upper
    }

    static func remainingCount(total: Int, startIndex: Int) -> Int {
        max(0, total - max(0, startIndex))
    }
}

enum ATHLTHWorkoutLibraryActivityScope: String {
    case all, runningOnly, other, strengthOnly, nonStrength

    static func primary(for activity: ATHLTHPlannedWorkoutType?) -> Self {
        switch activity {
        case .running, .walking: return .runningOnly
        case .strength: return .strengthOnly
        default: return .all
        }
    }

    static func additional(for activity: ATHLTHPlannedWorkoutType?) -> Self {
        activity == .strength ? .nonStrength : .other
    }

    static func editorSelection(requested: Self, activity: ATHLTHPlannedWorkoutType?,
                                advanced: Bool, planned: Bool) -> Self {
        if advanced && planned { return .all }
        return requested == .all ? .primary(for: activity) : requested
    }

    var includesRunningTemplates: Bool {
        self == .all || self == .runningOnly || self == .nonStrength
    }

    var initialCategory: ATHLTHPlannedWorkoutType? {
        switch self {
        case .runningOnly: return .running
        case .strengthOnly: return .strength
        default: return nil
        }
    }

    static func isPureRunning(_ blocks: [WorkoutTemplateBlock], declaredRunning: Bool) -> Bool {
        declaredRunning && !blocks.contains {
            !$0.isRestOrActiveRecovery && (
                $0.kind == .exercise || $0.cardioActivity == .walking ||
                $0.activityTag == "cycling" || $0.wellnessKind != nil
            )
        }
    }

    func includes(_ workout: PlannedSession) -> Bool {
        guard self != .all else { return true }
        if self == .strengthOnly || self == .nonStrength {
            let strength = ATHLTHPlannedWorkoutType.strength.matches(workout)
            return self == .strengthOnly ? strength : !strength
        }
        let pure = Self.isPureRunning(ATHLTHUnifiedWorkout.editorBlocks(from: workout),
                                    declaredRunning: ATHLTHPlannedWorkoutType.running.matches(workout))
        return self == .runningOnly ? pure : !pure
    }

    func includes(_ entry: WorkoutTemplateCatalogEntry) -> Bool {
        guard self != .all else { return true }
        if self == .strengthOnly || self == .nonStrength {
            let strength = ATHLTHPlannedWorkoutType.strength.matches(entry)
            return self == .strengthOnly ? strength : !strength
        }
        let pure = Self.isPureRunning(entry.blocks, declaredRunning: ATHLTHPlannedWorkoutType.running.matches(entry))
        return self == .runningOnly ? pure : !pure
    }
}

enum ATHLTHWorkoutLibraryCategoryLabel {
    static func title(_ category: String) -> String {
        switch category.lowercased() {
        case "all":
            return ATHLTHLocalization.choose(english: "All", norwegian: "Alle")
        case "hybrid":
            return ATHLTHLocalization.choose(english: "Hybrid", norwegian: "Kombinert")
        case "recovery":
            return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        case "cardio":
            return ATHLTHLocalization.choose(english: "Cardio", norwegian: "Kondisjon")
        case "stretching":
            return ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøying")
        case "other":
            return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        default:
            return ATHLTHPlannedWorkoutType(rawValue: category.lowercased())?.title ?? category
        }
    }
}

struct WorkoutTemplateLibraryView: View {
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var strengthSource: ATHLTHUnifiedLibraryScope = .athlth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var recents: LibraryRecentsStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    /// Keeps legacy running templates available through the unified workout library.
    var onStartRunning: ((RunningWorkoutTemplate) -> Void)? = nil
    var onSelectPlanned: ((PlannedSession) -> Void)? = nil

    /// Optional category from the new premium planned-workout selector.
    /// Other library entry points continue to start with "All".
    var initialCategory: ATHLTHPlannedWorkoutType? = nil
    var activityScope: ATHLTHWorkoutLibraryActivityScope = .all
    var publicOnly = false
    var unifiedScope: ATHLTHUnifiedLibraryScope? = nil
    @State private var showingLibraryRunningBuilder = false
    @State private var showingLibraryWorkoutBuilder = false

    @ObservedObject private var catalog = WorkoutTemplateCatalogStore.shared
    @State private var query = ""
    @State private var searchExpanded = false
    @FocusState private var searchFocused: Bool
    /// Search text the result engine sees after a brief, cancellable pause.
    /// Typing updates the field immediately without sorting all recipes.
    @State private var committedQuery = ""
    @State private var catalogResultsCache = CatalogResultsCache()
    @State private var selectedCategory = "All"
    @State private var favoritesOnly = false
    @State private var mineOnly = false
    @State private var visibleLimit = ATHLTHLibraryPagination.pageSize
    @State private var visibleStartIndex = 0
    @State private var alphabetJumpRevision = 0
    @State private var selectedMuscleFocus = "all"
    @State private var selectedWorkoutLevel = "all"
    @State private var selectedStrengthMuscles: Set<String> = []
    @State private var selectedStrengthStyle: WorkoutBlockGroupKind?
    @State private var selectedRunningType: RunningWorkoutType?
    @State private var selectedWorkoutDuration:
        ATHLTHWorkoutDiscoveryFilter.Duration = .any
    @State private var selectedExerciseName: String?
    @State private var showingExerciseFilter = false
    @State private var selectedDiscoverySort: DiscoverySort = .alphabetical
    @State private var displayMode: ATHLTHLibraryDisplayMode = .list
    @State private var preferredColumns = 0
    @State private var libraryViewWidth: CGFloat = 390

    /// This cache is view-owned and never publishes changes on its own.
    /// A changed filter/revision produces a different key; changes to other
    /// UI controls reuse the identical source entries without re-sorting.
    private struct CatalogResultsKey: Hashable {
        let contentRevision: Int
        let exerciseCatalogRevision: Int
        let query: String
        let category: String
        let focus: String
        let level: String
        let muscles: Set<String>
        let runningType: String?
        let duration: String
        let exerciseName: String?
        let strengthStyle: String?
        let sort: String
        let initialCategory: String?
        let activityScope: String
        let favoritesOnly: Bool
        let favoriteIDs: Set<String>
    }

    private final class CatalogResultsCache {
        private var lastKey: CatalogResultsKey?
        private var lastResults: [WorkoutTemplateCatalogEntry] = []

        func lookup(_ key: CatalogResultsKey) -> [WorkoutTemplateCatalogEntry]? {
            lastKey == key ? lastResults : nil
        }

        func store(_ results: [WorkoutTemplateCatalogEntry], key: CatalogResultsKey) {
            lastKey = key
            lastResults = results
        }
    }

    private enum DiscoverySort: String, CaseIterable, Identifiable {
        case alphabetical, shortest, longest
        var id: String { rawValue }
        var title: String {
            switch self {
            case .alphabetical: return ATHLTHLocalization.choose(
                english: "Alphabetical (A–Z)", norwegian: "Alfabetisk (A–Å)"
            )
            case .shortest: return ATHLTHLocalization.choose(
                english: "Shortest first", norwegian: "Kortest først"
            )
            case .longest: return ATHLTHLocalization.choose(
                english: "Longest first", norwegian: "Lengst først"
            )
            }
        }
    }
    @State private var advancedMode = false
    @State private var pendingCatalogAddition: WorkoutTemplateCatalogEntry?
    @State private var pendingRunningAddition: RunningWorkoutTemplate?
    // Prepared once on selection, never rebuilt during sheet layout.
    @State private var pendingTargetSteps: [WorkoutTemplateBlock] = []
    @State private var previewedWorkoutSource: SelectedWorkoutSource?
    @State private var detailedWorkoutSource: SelectedWorkoutSource?
    @State private var inspectedWorkoutSource: SelectedWorkoutSource?
    @State private var detailAddAfterDismiss: SelectedWorkoutSource?
    // Complete the choice only once the unified target sheet is dismissed.
    @State private var previewGoalAfterDismiss: (
        source: SelectedWorkoutSource, decision: ATHLTHWorkoutGoalSheetDecision
    )?

    /// All workout categories use the same recipe preview and editor.
    private enum SelectedWorkoutSource: Identifiable {
        case saved(PlannedSession)
        case catalog(WorkoutTemplateCatalogEntry)
        case running(RunningWorkoutTemplate)

        var id: String {
            switch self {
            case .saved(let value): return "saved-\(value.id.uuidString)"
            case .catalog(let value): return "catalog-\(value.id.uuidString)"
            case .running(let value): return "running-\(value.id.uuidString)"
            }
        }

        var workout: PlannedSession {
            switch self {
            case .saved(let value): return value
            case .catalog(let value): return value.plannedSession()
            case .running(let value): return value.plannedSession()
            }
        }
    }

    @State private var showingPersonalizationQuestion = false
    @State private var pendingQuickGoalDecision: ATHLTHWorkoutGoalSheetDecision?
    @State private var showingCatalogPersonalization = false
    @State private var showingRunningPersonalization = false
    @State private var catalogPersonalBlocks: [WorkoutTemplateBlock] = []
    @State private var catalogHistoryIndex:
        [UUID: ATHLTHLibraryWorkoutHistory.Summary] = [:]
    @State private var ownedCompletionHistory: [StructuredWorkoutCompletion] = []
    @State private var runningHistoryIndex:
        [UUID: ATHLTHLibraryWorkoutHistory.Summary] = [:]
    @State private var pendingHistoryRefresh: Task<Void, Never>?

    /// Configure the library's initial category without changing its
    /// behaviour for the Home, Community and general Library entry points.
    init(
        onStartRunning: ((RunningWorkoutTemplate) -> Void)? = nil,
        onSelectPlanned: ((PlannedSession) -> Void)? = nil,
        initialCategory: ATHLTHPlannedWorkoutType? = nil,
        activityScope: ATHLTHWorkoutLibraryActivityScope = .all,
        publicOnly: Bool = false,
        unifiedScope: ATHLTHUnifiedLibraryScope? = nil,
        initialQuery: String = ""
    ) {
        self.activityScope = activityScope
        self.publicOnly = publicOnly
        self.unifiedScope = unifiedScope
        self.onStartRunning = onStartRunning
        self.onSelectPlanned = onSelectPlanned
        self.initialCategory = initialCategory
        _query = State(initialValue: initialQuery)
        _committedQuery = State(initialValue: initialQuery)
        _searchExpanded = State(initialValue: !initialQuery.isEmpty)
        _selectedCategory = State(
            initialValue: initialCategory?.catalogCategory ?? "All"
        )
    }

    private func loadHistory() {
        // The selection sheet does not display workout history. Avoid disk reads
        // and history indexing while the user is just choosing a template.
        guard onSelectPlanned == nil else { return }
        let completions = StructuredWorkoutCompletionStore.load(
            userID: session.profile.userID
        )
        ownedCompletionHistory = completions
        catalogHistoryIndex = ATHLTHLibraryWorkoutHistory.catalogOriginalIndex(
            completions: completions
        )
        runningHistoryIndex = ATHLTHLibraryWorkoutHistory.runningIndex(
            records: ATHLTHRunningPerformanceHistory.load(
                userID: session.profile.userID
            )
        )
    }

    /// Library selection is shared by Plan and My Workouts. It must not
    /// automatically make a public recipe's targets the athlete's targets.
    private func personalCatalogBlocks(_ entry: WorkoutTemplateCatalogEntry) -> [WorkoutTemplateBlock] {
        let base = ATHLTHWorkoutLibraryPersonalization.blankTargets(entry.blocks)
        return ATHLTHWorkoutUserTargetsStore.load(
            userID: session.profile.userID.uuidString, workoutID: entry.id, original: base
        ) ?? base
    }

    private func persistCatalogTargets(_ entry: WorkoutTemplateCatalogEntry, blocks: [WorkoutTemplateBlock]) {
        ATHLTHWorkoutUserTargetsStore.save(
            userID: session.profile.userID.uuidString, workoutID: entry.id,
            original: ATHLTHWorkoutLibraryPersonalization.blankTargets(entry.blocks),
            customized: blocks
        )
    }

    private func personalRunningTemplate(_ source: RunningWorkoutTemplate) -> RunningWorkoutTemplate {
        guard source.isBuiltIn else { return source }
        return ATHLTHRunningPrivateWorkoutStore.load(
            userID: session.profile.userID, source: source
        ) ?? ATHLTHRunningLibraryDefaults.unpersonalized(source)
    }

    private func addCatalogToPlan(
        _ entry: WorkoutTemplateCatalogEntry,
        blocks: [WorkoutTemplateBlock]
    ) {
        let signpost = ATHLTHPerformance.begin("LibraryAddCatalogWorkout")
        defer { ATHLTHPerformance.end("LibraryAddCatalogWorkout", id: signpost) }
        var source = entry.plannedSession()
        source.workoutBlocks = blocks
        // Adding an original to a plan must not create an unchanged personal
        // library copy. The scheduled workout owns its own plan instance.
        onSelectPlanned?(source)
    }

    private func addRunningToPlan(_ source: RunningWorkoutTemplate) {
        // The athlete chose this source explicitly. Using it in a plan never
        // saves an extra template or silently substitutes a personal variant.
        let selected = personalRunningTemplate(source)
        var planned = selected.plannedSession()
        if source.isBuiltIn {
            let base = ATHLTHUnifiedWorkout.editorBlocks(from: planned)
            if let targets = ATHLTHWorkoutUserTargetsStore.load(
                userID: session.profile.userID.uuidString, workoutID: source.id, original: base
            ) {
                planned.workoutBlocks = targets
            }
            planned.workoutTemplateID = source.id
        }
        onSelectPlanned?(planned)
    }

    private func chooseCatalogForPlan(_ entry: WorkoutTemplateCatalogEntry) {
        let signpost = ATHLTHPerformance.begin("LibraryChooseCatalogWorkout")
        defer { ATHLTHPerformance.end("LibraryChooseCatalogWorkout", id: signpost) }
        if ATHLTHWorkoutFirstUsePolicy.asksForTargets(
            advanced: advancedMode, hasPersonalCopy: false
        ) {
            pendingCatalogAddition = entry
            pendingRunningAddition = nil
            // Synchronously install the real 8+ steps before presentation.
            // The advanced editor must never appear with a transient 0 steps.
            catalogPersonalBlocks = personalCatalogBlocks(entry)
            pendingTargetSteps = catalogPersonalBlocks
            showingPersonalizationQuestion = true
        } else {
            addCatalogToPlan(entry, blocks: personalCatalogBlocks(entry))
        }
    }

    /// Every saved library workout enters the same compact preview and
    /// optional goal picker as a catalog workout. Never mutate the original.
    private func completePreviewGoal(
        _ source: SelectedWorkoutSource,
        decision: ATHLTHWorkoutGoalSheetDecision
    ) {
        switch decision {
        case .cancel:
            return
        case .advanced:
            // The existing plan editor owns advanced workout changes.
            onSelectPlanned?(source.workout)
        case .continueWith(let goal):
            switch source {
            case .saved(let workout):
                var copy = workout
                if goal != .none {
                    copy.workoutBlocks = ATHLTHWorkoutQuickGoalApplier.apply(
                        goal, to: ATHLTHUnifiedWorkout.editorBlocks(from: workout)
                    )
                }
                onSelectPlanned?(copy)
            case .catalog(let entry):
                let blocks = ATHLTHWorkoutQuickGoalApplier.apply(goal, to: personalCatalogBlocks(entry))
                if goal != .none { persistCatalogTargets(entry, blocks: blocks) }
                addCatalogToPlan(entry, blocks: blocks)
            case .running(let running):
                var copy = running.plannedSession()
                if goal != .none {
                    copy.workoutBlocks = ATHLTHWorkoutQuickGoalApplier.apply(
                        goal, to: ATHLTHUnifiedWorkout.editorBlocks(from: copy)
                    )
                }
                onSelectPlanned?(copy)
            }
        }
    }

    private func chooseRunningForPlan(_ source: RunningWorkoutTemplate) {
        guard source.isBuiltIn,
              ATHLTHWorkoutFirstUsePolicy.asksForTargets(
                advanced: advancedMode,
                hasPersonalCopy: ATHLTHRunningPrivateWorkoutStore.load(
                    userID: session.profile.userID, source: source
                 ) != nil
              ) else {
            addRunningToPlan(source)
            return
        }
        pendingRunningAddition = source
        pendingCatalogAddition = nil
        let base = ATHLTHUnifiedWorkout.editorBlocks(
            from: personalRunningTemplate(source).plannedSession()
        )
        pendingTargetSteps = ATHLTHWorkoutUserTargetsStore.load(
            userID: session.profile.userID.uuidString, workoutID: source.id, original: base
        ) ?? base
        showingPersonalizationQuestion = true
    }

    private func saveFirstAdditionWithoutTargets() {
        if let entry = pendingCatalogAddition {
            addCatalogToPlan(entry, blocks: personalCatalogBlocks(entry))
        } else if let source = pendingRunningAddition {
            addRunningToPlan(source)
        }
        pendingCatalogAddition = nil
        pendingRunningAddition = nil
    }

    /// A first-use selection may provide one small target or explicitly none.
    /// Apply it to a private copy, never to the original catalogue model.
    private func addFirstWorkout(with goal: ATHLTHWorkoutQuickTarget) {
        guard goal != .none else {
            saveFirstAdditionWithoutTargets()
            return
        }

        if let entry = pendingCatalogAddition {
            let edited = ATHLTHWorkoutQuickGoalApplier.apply(goal, to: personalCatalogBlocks(entry))
            persistCatalogTargets(entry, blocks: edited)
            addCatalogToPlan(entry, blocks: edited)
        } else if let source = pendingRunningAddition {
            if case .pacePlan = goal {
                // A legacy running template compresses repeated intervals.
                // Preserve individual drag/recovery selection by storing its
                // personal expanded timeline in the shared workout engine.
                let selected = personalRunningTemplate(source)
                var personal = selected.plannedSession()
                let base = ATHLTHUnifiedWorkout.editorBlocks(from: personal)
                let edited = ATHLTHWorkoutQuickGoalApplier.apply(goal, to: pendingTargetSteps)
                ATHLTHWorkoutUserTargetsStore.save(
                    userID: session.profile.userID.uuidString, workoutID: source.id,
                    original: base, customized: edited
                )
                personal.workoutBlocks = edited
                personal.workoutTemplateID = source.id
                onSelectPlanned?(personal)
            } else {
                let customized = ATHLTHWorkoutQuickGoalApplier.apply(
                    goal, to: personalRunningTemplate(source)
                )
                ATHLTHRunningPrivateWorkoutStore.save(
                    userID: session.profile.userID, source: source, customized: customized
                )
                ATHLTHWorkoutUserTargetsStore.reset(
                    userID: session.profile.userID.uuidString, workoutID: source.id
                )
                addRunningToPlan(source)
            }
        }
        pendingCatalogAddition = nil
        pendingRunningAddition = nil
        pendingTargetSteps = []
    }

    /// Avoid showing a second sheet while the goal sheet is still closing.
    private func finishQuickGoalSelectionAfterDismissal() {
        let decision = pendingQuickGoalDecision
        pendingQuickGoalDecision = nil

        switch decision {
        case .continueWith(let goal):
            addFirstWorkout(with: goal)
        case .advanced:
            if pendingCatalogAddition != nil {
                // Already prepared before the first sheet appeared.
                showingCatalogPersonalization = true
            } else if pendingRunningAddition != nil {
                showingRunningPersonalization = true
            }
        case .cancel, .none:
            pendingCatalogAddition = nil
            pendingRunningAddition = nil
        }
    }

    private let strengthLevels = ["all", "Beginner", "Intermediate", "Advanced", "Expert"]

    /// Use exactly the same localized anatomical groups as the exercise library.
    private var strengthMuscleChoices: [String] {
        ATHLTHExerciseMuscleFilterPresentation.sorted(
            exerciseLibrary.bodyParts, title: exerciseLibrary.localizedBodyPartTitle
        )
    }

    /// Only resolve missing exercise metadata when a muscle filter is active.
    /// The library memoizes exact references per catalog revision.
    private func resolvedFilterMuscles(in blocks: [WorkoutTemplateBlock]) -> [String] {
        guard !selectedStrengthMuscles.isEmpty else { return [] }
        return blocks.flatMap { block -> [String] in
            guard block.kind == .exercise,
                  block.exerciseSnapshot?.primaryMuscles.isEmpty != false,
                  let entry = exerciseLibrary.entryForWorkoutArtwork(block) else { return [] }
            return [entry.bodyPart].compactMap { $0 } + entry.exercise.primaryMuscles + entry.exercise.secondaryMuscles
        }
    }

    private func toggleStrengthMuscle(_ muscle: String) {
        if selectedStrengthMuscles.contains(muscle) {
            selectedStrengthMuscles.remove(muscle)
        } else {
            selectedStrengthMuscles.insert(muscle)
        }
    }

    private func clearStrengthFilters() {
        selectedStrengthMuscles.removeAll()
        clearStrengthRefinements()
    }

    private func clearStrengthRefinements() {
        selectedStrengthStyle = nil
        selectedWorkoutLevel = "all"
        selectedWorkoutDuration = .any
        selectedExerciseName = nil
        selectedDiscoverySort = .alphabetical
    }

    private var usesPickerSourceTabs: Bool {
        unifiedScope == nil && !publicOnly && (onSelectPlanned != nil || initialCategory == .strength)
    }

    private var effectiveScope: ATHLTHUnifiedLibraryScope? {
        unifiedScope ?? (usesPickerSourceTabs ? strengthSource : nil)
    }

    private var pickerSourceSelection: Binding<ATHLTHUnifiedLibraryScope> {
        Binding(
            get: { strengthSource },
            set: { source in
                strengthSource = source
                favoritesOnly = source == .favorites
                mineOnly = source == .mine
            }
        )
    }

    private var isStrengthScope: Bool {
        initialCategory == .strength ||
            (initialCategory == nil && selectedCategory == "Strength")
    }

    private var isRunningScope: Bool {
        initialCategory == .running ||
            (initialCategory == nil && selectedCategory == "Running")
    }

    private var availableExerciseNames: [String] {
        let names = catalog.entries.flatMap {
            ATHLTHWorkoutLibraryExerciseIndex.availableExercises(in: $0.blocks)
        } + session.personalWorkoutTemplates.flatMap {
            ATHLTHWorkoutLibraryExerciseIndex.availableExercises(
                in: ATHLTHUnifiedWorkout.editorBlocks(from: $0)
            )
        }
        return Array(Set(names)).sorted {
            $0.compare($1, options: [.caseInsensitive, .numeric],
                       locale: ATHLTHExerciseAlphabet.locale) == .orderedAscending
        }
    }

    private var discoveryFilter: ATHLTHWorkoutDiscoveryFilter {
        ATHLTHWorkoutDiscoveryFilter(
            muscleGroups: isStrengthScope ? selectedStrengthMuscles : [],
            runningType: isRunningScope ? selectedRunningType : nil,
            duration: selectedWorkoutDuration,
            exerciseName: selectedExerciseName,
            strengthStyle: isStrengthScope ? selectedStrengthStyle : nil
        )
    }

    private var hasDiscoveryFilters: Bool {
        !selectedStrengthMuscles.isEmpty ||
        selectedStrengthStyle != nil ||
        selectedRunningType != nil ||
        selectedWorkoutDuration != .any ||
        selectedExerciseName != nil ||
        selectedDiscoverySort != .alphabetical ||
        (initialCategory == .strength && selectedWorkoutLevel != "all")
    }

    /// Apply the same Norwegian A–Å order to saved, scheduled, catalog and
    /// running workouts. Duration modes retain alphabetical tie-breaking.
    private func discoverySorted<T>(
        _ items: [T],
        title: (T) -> String,
        durationMinutes: (T) -> Double?
    ) -> [T] {
        let alphabetized = items.sorted {
            title($0).compare(
                title($1),
                options: [.caseInsensitive, .numeric],
                locale: ATHLTHExerciseAlphabet.locale
            ) == .orderedAscending
        }
        guard selectedDiscoverySort != .alphabetical else {
            return alphabetized
        }
        return alphabetized.enumerated().sorted { lhs, rhs in
            let left = durationMinutes(lhs.element)
            let right = durationMinutes(rhs.element)
            switch (left, right) {
            case (nil, nil):
                return lhs.offset < rhs.offset
            case (nil, _):
                return false
            case (_, nil):
                return true
            case (let a?, let b?):
                if a == b { return lhs.offset < rhs.offset }
                return selectedDiscoverySort == .shortest ? a < b : a > b
            }
        }.map(\.element)
    }

    private func focusName(_ focus: String) -> String {
        switch focus {
        case "chest": return ATHLTHLocalization.choose(english: "Chest", norwegian: "Bryst")
        case "back": return ATHLTHLocalization.choose(english: "Back", norwegian: "Rygg")
        case "legs": return ATHLTHLocalization.choose(english: "Legs", norwegian: "Bein")
        case "shoulders": return ATHLTHLocalization.choose(english: "Shoulders", norwegian: "Skuldre")
        case "arms": return ATHLTHLocalization.choose(english: "Arms", norwegian: "Armer")
        case "glutes": return ATHLTHLocalization.choose(english: "Glutes", norwegian: "Sete")
        case "fullbody": return ATHLTHLocalization.choose(english: "Full body", norwegian: "Fullkropp")
        case "core": return ATHLTHLocalization.choose(english: "Core", norwegian: "Kjerne")
        case "home": return ATHLTHLocalization.choose(english: "At home", norwegian: "Hjemme")
        case "biceps": return "Biceps"
        case "triceps": return "Triceps"
        case "quads": return ATHLTHLocalization.choose(english: "Quads", norwegian: "Forside lår")
        case "hamstrings": return ATHLTHLocalization.choose(english: "Hamstrings", norwegian: "Bakside lår")
        case "calves": return ATHLTHLocalization.choose(english: "Calves", norwegian: "Legger")
        default: return ATHLTHLocalization.choose(english: "All muscles", norwegian: "Alle muskelgrupper")
        }
    }

    private func levelName(_ level: String) -> String {
        switch level {
        case "Beginner": return ATHLTHLocalization.choose(english: "Beginner", norwegian: "Nybegynner")
        case "Intermediate": return ATHLTHLocalization.choose(english: "Intermediate", norwegian: "Middels")
        case "Advanced": return ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert")
        case "Expert": return ATHLTHLocalization.choose(english: "Expert", norwegian: "Ekspert")
        default: return ATHLTHLocalization.choose(english: "All levels", norwegian: "Alle nivåer")
        }
    }

    private func levelMatches(_ entry: WorkoutTemplateCatalogEntry) -> Bool {
        guard selectedWorkoutLevel != "all" else { return true }
        let text = entry.difficulty.lowercased()
        let accepted = [selectedWorkoutLevel.lowercased(), levelName(selectedWorkoutLevel).lowercased()]
        return accepted.contains(text) || entry.tags.contains(selectedWorkoutLevel.lowercased())
    }

    private var categories: [String] {
        ATHLTHWorkoutLibraryCategoryOrder.ordered(
            catalog.entries.map(\.categoryTitle) +
            ATHLTHPlannedWorkoutType.defaultOrder.map(\.catalogCategory) +
            ["Recovery"]
        )
    }

    private var effectiveMineOnly: Bool {
        effectiveScope.map { $0 == .mine } ?? mineOnly
    }

    private var effectiveFavoritesOnly: Bool {
        effectiveScope.map { $0 == .favorites } ?? favoritesOnly
    }

    private var sourceFilter: ATHLTHWorkoutLibrarySourceFilter {
        ATHLTHWorkoutLibrarySourceFilter(
            favoritesOnly: effectiveFavoritesOnly,
            mineOnly: effectiveMineOnly
        )
    }

    private var builtInRunningTemplates: [RunningWorkoutTemplate] {
        // Standalone pickers may include personal templates, but the Public tab must not.
        (publicOnly || effectiveScope == .athlth) ? RunningWorkoutLibraryStore.builtInTemplates : runningLibrary.allTemplates
    }

    /// Built-in running workouts share the same search, category and favorite
    /// filters as catalog workouts, without creating another library section.
    private var filteredRunningTemplates: [RunningWorkoutTemplate] {
        guard activityScope.includesRunningTemplates,
              (selectedCategory == "All" || selectedCategory == "Running") &&
                selectedMuscleFocus == "all" && selectedWorkoutLevel == "all"
        else { return [] }

        let clean = committedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = discoveryFilter
        let matching = builtInRunningTemplates.filter { workout in
            guard filter.matches(workout) else { return false }
            guard sourceFilter.matches(
                isPersonal: !workout.isBuiltIn,
                isFavorite: favorites.isFavorite(
                    .workout, itemID: workout.id.uuidString
                )
            ) else { return false }
            return clean.isEmpty || ATHLTHWorkoutSearch.matches(
                clean, texts: [workout.title, workout.summary, workout.type.title]
            )
        }
        // Always preserve immutable originals in the library, even when the
        // athlete has a saved and renamed customization of the same recipe.
        return discoverySorted(matching, title: { $0.title }) {
            $0.estimatedDurationSeconds.map { $0 / 60 }
        }
    }

    private var filteredEntries:
        [WorkoutTemplateCatalogEntry] {
        // Published/catalog recipes never qualify as "Mine". Returning here
        // avoids scanning the catalog when the athlete wants personal copies.
        guard !effectiveMineOnly else { return [] }
        let key = CatalogResultsKey(
            contentRevision: catalog.contentRevision,
            exerciseCatalogRevision: selectedStrengthMuscles.isEmpty ? 0 : exerciseLibrary.catalogRevision,
            query: committedQuery,
            category: selectedCategory,
            focus: selectedMuscleFocus,
            level: selectedWorkoutLevel,
            muscles: selectedStrengthMuscles,
            runningType: selectedRunningType?.rawValue,
            duration: selectedWorkoutDuration.rawValue,
            exerciseName: selectedExerciseName,
            strengthStyle: selectedStrengthStyle.map { String(describing: $0) },
            sort: selectedDiscoverySort.rawValue,
            initialCategory: initialCategory?.rawValue,
            activityScope: activityScope.rawValue,
            favoritesOnly: effectiveFavoritesOnly,
            favoriteIDs: effectiveFavoritesOnly ? Set(favorites.favorites.filter { $0.itemType == .workout }.map(\.itemID)) : []
        )
        // Favorite IDs and the active favorite filter are part of the key;
        // even an empty favorite tab cannot reuse the public results.
        if let cached = catalogResultsCache.lookup(key) {
            return cached
        }
        let signpost = ATHLTHPerformance.begin("LibraryFilterCatalog")
        defer { ATHLTHPerformance.end("LibraryFilterCatalog", id: signpost) }
        let needle = ATHLTHWorkoutSearch.normalized(committedQuery)
        let filter = discoveryFilter

        let matching = catalog.entries.filter { entry in
            // Exclude irrelevant activities before inspecting workout blocks.
            // A strength-only filter must not scan hundreds of running steps.
            let categoryMatches =
                selectedCategory == "All" ||
                entry.categoryTitle == selectedCategory ||
                (selectedCategory == "Hybrid" &&
                 ATHLTHPlannedWorkoutType.custom.matches(entry)) ||
                (selectedCategory == "Custom" &&
                 ATHLTHPlannedWorkoutType.custom.matches(entry))
            guard categoryMatches, levelMatches(entry), activityScope.includes(entry) else { return false }
            // Search, source tags and favorite IDs are cheap metadata checks.
            // Reject these first, before walking blocks or estimating duration.
            guard catalog.matchesSearch(entry, normalizedNeedle: needle),
                  selectedMuscleFocus == "all" ||
                    entry.tags.contains(selectedMuscleFocus),
                  sourceFilter.matches(
                    isPersonal: false,
                    isFavorite: favorites.isFavorite(
                        .workout, itemID: entry.id.uuidString
                    )
                  )
            else { return false }
            return filter.matches(entry, resolvedMuscles: resolvedFilterMuscles(in: entry.blocks))
        }
        let result = discoverySorted(matching, title: { $0.title }) {
            $0.estimatedDurationMinutes.map(Double.init)
        }
        catalogResultsCache.store(result, key: key)
        return result
    }

    private var filteredSavedWorkouts: [PlannedSession] {
        guard !publicOnly, effectiveScope != .athlth,
              effectiveScope != nil || onSelectPlanned != nil else { return [] }
        let clean = committedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = discoveryFilter
        // Most library visits have no specialised filter. Only build the
        // publisher metadata index when a muscle/level/type filter needs it.
        let needMetadata = !selectedStrengthMuscles.isEmpty ||
            selectedRunningType != nil ||
            (initialCategory == .strength && selectedWorkoutLevel != "all")
        let originals: [UUID: WorkoutTemplateCatalogEntry] = needMetadata
            ? Dictionary(
                catalog.entries.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            ) : [:]
        let matching = session.personalWorkoutTemplates.filter { workout in
            guard !social.isMarketplaceCreatorBlocked(workout.sharedSourceOwnerID), sourceFilter.matches(
                isPersonal: true,
                isFavorite: favorites.isFavorite(
                    .workout, itemID: workout.id.uuidString
                )
            ) else { return false }
            let matchesCategory = selectedCategory == "All" ||
                (selectedCategory == "Recovery" &&
                 (workout.kind == .recovery || workout.workoutCategory == "recovery" ||
                  workout.workoutCategory?.hasPrefix("wellness.") == true)) ||
                (selectedCategory == "Hybrid" &&
                 ATHLTHPlannedWorkoutType.custom.matches(workout)) ||
                (ATHLTHPlannedWorkoutType(
                    rawValue: selectedCategory.lowercased()
                )?.matches(workout) ??
                    (workout.kind.title == selectedCategory))
            guard matchesCategory, activityScope.includes(workout) else { return false }
            let source = workout.workoutTemplateID.flatMap { originals[$0] } ??
                workout.sharedSourceSessionID.flatMap { originals[$0] }
            guard filter.matches(workout, catalogEntry: source,
                                 resolvedMuscles: resolvedFilterMuscles(in: workout.resolvedWorkoutBlocks)),
                  !isStrengthScope ||
                    selectedWorkoutLevel == "all" ||
                    (source.map(levelMatches) ?? false)
            else { return false }
            return clean.isEmpty || ATHLTHWorkoutSearch.matches(
                clean, texts: [workout.title, workout.notes ?? ""]
            )
        }
        return discoverySorted(matching, title: { $0.title }) {
            $0.durationMinutes.map(Double.init)
        }
    }

    /// Index the complete filtered list, not just the mounted 50 cards.
    /// Result group order matches the sections rendered below.
    private func workoutAlphabetTargets(
        entries: [WorkoutTemplateCatalogEntry],
        running: [RunningWorkoutTemplate],
        saved: [PlannedSession]
    ) -> ATHLTHWorkoutAlphabetPage.Index {
        var index = ATHLTHWorkoutAlphabetPage.Index()
        var offset = 0
        for workout in saved {
            index.register(title: workout.title, id: workout.id, offset: offset)
            offset += 1
        }
        for entry in entries {
            index.register(title: entry.title, id: entry.id, offset: offset)
            offset += 1
        }
        for workout in running {
            index.register(title: workout.title, id: workout.id, offset: offset)
            offset += 1
        }
        return index
    }

    private var pageFilterKey: String {
        [committedQuery, selectedCategory, selectedMuscleFocus,
         selectedWorkoutLevel, selectedWorkoutDuration.rawValue,
         selectedRunningType?.rawValue ?? "",
         selectedStrengthMuscles.sorted().joined(separator: ","),
         selectedStrengthStyle.map { String(describing: $0) } ?? "",
         selectedExerciseName ?? "", selectedDiscoverySort.rawValue,
         String(favoritesOnly), String(mineOnly),
         strengthSource.rawValue, unifiedScope?.rawValue ?? ""].joined(separator: "|")
    }

    var body: some View {
        GeometryReader { geometry in
            let inspectorWidth = ATHLTHDeviceRole.isIPad && onSelectPlanned == nil
                ? ATHLTHStudioLibraryInspectorPolicy.width(
                    availableWidth: geometry.size.width,
                    accessibility: dynamicTypeSize.isAccessibilitySize)
                : nil
            HStack(spacing: 0) {
                libraryContent(usesInspector: inspectorWidth != nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let inspectorWidth, let source = inspectedWorkoutSource, session.signedIn {
                    Divider()
                    NavigationStack {
                        inspectorDetail(source)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button {
                                        inspectedWorkoutSource = nil
                                    } label: {
                                        Image(systemName: "xmark")
                                            .frame(minWidth: 44, minHeight: 44)
                                    }
                                    .accessibilityLabel(ATHLTHLocalization.choose(
                                        english: "Close workout details", norwegian: "Lukk øktdetaljer"))
                                }
                            }
                    }
                    .id(source.id)
                    .frame(width: inspectorWidth)
                    .accessibilityIdentifier("athlth-ipad-library-workout-inspector")
                }
            }
        }
        .onChange(of: session.profile.userID) { _, _ in inspectedWorkoutSource = nil }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn { inspectedWorkoutSource = nil }
        }
    }

    private func libraryContent(usesInspector: Bool) -> some View {
        // The library can contain hundreds of imported interval recipes.
        // Search/sort once per view update, not for every empty-state check,
        // alphabet index and lazy-grid ForEach in the same render pass.
        let allEntries = filteredEntries
        let allRunningTemplates = filteredRunningTemplates
        let allSavedWorkouts = filteredSavedWorkouts
        // Only library templates are selectable, never calendar/plan instances.
        let totalResults = allEntries.count + allRunningTemplates.count +
            allSavedWorkouts.count
        let savedOffset = 0
        let catalogOffset = savedOffset + allSavedWorkouts.count
        let runningOffset = catalogOffset + allEntries.count
        // Virtual page across the three library sources.
        let visibleSavedWorkouts = Array(allSavedWorkouts[
            ATHLTHWorkoutAlphabetPage.range(
                startIndex: visibleStartIndex, limit: visibleLimit,
                offset: savedOffset, count: allSavedWorkouts.count
            )
        ])
        let visibleEntries = Array(allEntries[
            ATHLTHWorkoutAlphabetPage.range(
                startIndex: visibleStartIndex, limit: visibleLimit,
                offset: catalogOffset, count: allEntries.count
            )
        ])
        let visibleRunningTemplates = Array(allRunningTemplates[
            ATHLTHWorkoutAlphabetPage.range(
                startIndex: visibleStartIndex, limit: visibleLimit,
                offset: runningOffset, count: allRunningTemplates.count
            )
        ])
        let shownResults = visibleEntries.count + visibleRunningTemplates.count +
            visibleSavedWorkouts.count
        let alphabetIndex = workoutAlphabetTargets(
            entries: allEntries,
            running: allRunningTemplates,
            saved: allSavedWorkouts
        )
        return VStack(spacing: 0) {
        if usesPickerSourceTabs {
            pickerSourceHeader
                .padding(.horizontal, ATHLTHLibraryAlphabetLayout.leading)
                .padding(.top, 12)
            libraryDisplayHeader(totalResults: totalResults)
                .padding(.horizontal, ATHLTHLibraryAlphabetLayout.leading)
                .padding(.top, 7)
            if searchExpanded {
                librarySearchBar
                    .padding(.horizontal, ATHLTHLibraryAlphabetLayout.leading)
            }
            libraryCategoryFilters
                .padding(.leading, ATHLTHLibraryAlphabetLayout.leading)
                .padding(.vertical, 7)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if !usesPickerSourceTabs {
                    libraryDisplayHeader(totalResults: totalResults)
                    if searchExpanded {
                        librarySearchBar
                    }
                }

                if !usesPickerSourceTabs {
                    libraryCategoryFilters
                        .padding(.trailing, -(alphabetIndex.targets.isEmpty ? 18 : 42))
                }

                if visibleEntries.isEmpty && visibleRunningTemplates.isEmpty &&
                   visibleSavedWorkouts.isEmpty {
                    VStack(spacing: 14) {
                        ContentUnavailableView(
                            effectiveFavoritesOnly
                                ? ATHLTHLocalization.choose(
                                    english: "No favorite workouts",
                                    norwegian: "Ingen favorittøkter"
                                )
                                : effectiveMineOnly
                                    ? ATHLTHLocalization.choose(
                                        english: "No saved workouts",
                                        norwegian: "Ingen egne økter"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english: "No matching workouts",
                                        norwegian: "Ingen økter passer filtrene"
                                    ),
                            systemImage: effectiveFavoritesOnly ? "star" :
                                effectiveMineOnly ? "person.crop.circle" :
                                "line.3.horizontal.decrease.circle",
                            description: Text(
                                effectiveFavoritesOnly
                                    ? ATHLTHLocalization.choose(
                                        english: "Mark a workout with the star to find it here.",
                                        norwegian: "Merk økter med stjernen for å finne dem her."
                                    )
                                    : effectiveMineOnly
                                        ? ATHLTHLocalization.choose(
                                            english: "Save or create your own workout.",
                                            norwegian: "Lagre eller opprett din egen treningsøkt."
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "Try a different workout type or duration.",
                                            norwegian: "Prøv en annen økttype eller varighet."
                                        )
                            )
                        )
                        if hasDiscoveryFilters || (unifiedScope == nil && (favoritesOnly || mineOnly)) || selectedCategory != "All" || !query.isEmpty {
                            Button(ATHLTHLocalization.choose(
                                english: "Clear filters", norwegian: "Nullstill filtre"
                            )) {
                                selectedCategory = initialCategory?.catalogCategory ?? "All"
                                selectedMuscleFocus = "all"
                                query = ""
                                committedQuery = ""
                                selectedStrengthMuscles = []
                                selectedStrengthStyle = nil
                                selectedRunningType = nil
                                selectedWorkoutDuration = .any
                                selectedWorkoutLevel = "all"
                                selectedExerciseName = nil
                                selectedDiscoverySort = .alphabetical
                                if effectiveScope == nil {
                                    favoritesOnly = false
                                    mineOnly = false
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ATHLTHTheme.accentDeep)
                        }
                    }
                    .padding(.top, 25)
                } else {
                    LazyVGrid(columns: libraryColumns, spacing: 10) {
                    ForEach(visibleSavedWorkouts) { workout in
                        if onSelectPlanned != nil {
                            pickerSavedTile(workout)
                                .id(workout.id)
                        } else {
                            ownedWorkoutTile(workout, usesInspector: usesInspector)
                                .id(workout.id)
                        }
                    }
                    ForEach(visibleEntries) { entry in
                        VStack(alignment: .leading, spacing: 0) {
                        ZStack(alignment: .topTrailing) {
                            Group {
                                if onSelectPlanned != nil {
                                Button {
                                    detailedWorkoutSource = .catalog(entry)
                                } label: {
                                    catalogTile(entry)
                                }
                                .buttonStyle(.plain)
                            } else if usesInspector {
                                Button { inspectedWorkoutSource = .catalog(entry) } label: {
                                    catalogTile(entry)
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink {
                                    WorkoutTemplateDetailView(entry: entry)
                                } label: {
                                    catalogTile(entry)
                                }
                                .buttonStyle(.plain)
                                }
                            }
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    recents.markUsed(
                                        .workout,
                                        itemID:
                                            entry.id.uuidString,
                                        title: entry.title,
                                        subtitle:
                                            entry.categoryTitle,
                                        icon:
                                            entry.systemImage
                                    )
                                }
                            )

                            LibraryFavoriteButton(
                                kind: .workout,
                                itemID:
                                    entry.id.uuidString,
                                title: entry.title,
                                subtitle:
                                    entry.categoryTitle,
                                icon: entry.systemImage
                            )
                            .padding(12)
                        }
                        .modifier(PickerWorkoutAddAction(
                            enabled: onSelectPlanned != nil,
                            compact: displayMode == .grid,
                            action: { chooseWorkoutForPlan(.catalog(entry)) }
                        ))
                        }
                        .id(entry.id)
                    }

                    ForEach(visibleRunningTemplates) { workout in
                        VStack(alignment: .leading, spacing: 0) {
                        ZStack(alignment: .topTrailing) {
                            Group {
                                if onSelectPlanned != nil {
                                Button {
                                    detailedWorkoutSource = .running(workout)
                                } label: {
                                    runningTile(workout)
                                }
                                .buttonStyle(.plain)
                            } else if usesInspector {
                                Button { inspectedWorkoutSource = .running(workout) } label: {
                                    runningTile(workout)
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink {
                                    RunningWorkoutDetailView(
                                        workout: workout,
                                        selectionTitle: nil,
                                        onSelect: nil,
                                        onStart: onStartRunning
                                    )
                                } label: {
                                    runningTile(workout)
                                }
                                .buttonStyle(.plain)
                                }
                            }
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    recents.markUsed(
                                        .workout,
                                        itemID: workout.id.uuidString,
                                        title: workout.title,
                                        subtitle: workout.type.title,
                                        icon: workout.type.systemImage
                                    )
                                }
                            )

                            LibraryFavoriteButton(
                                kind: .workout,
                                itemID: workout.id.uuidString,
                                title: workout.title,
                                subtitle: workout.type.title,
                                icon: workout.type.systemImage
                            )
                            .padding(12)
                        }
                        .modifier(PickerWorkoutAddAction(
                            enabled: onSelectPlanned != nil,
                            compact: displayMode == .grid,
                            action: { chooseWorkoutForPlan(.running(workout)) }
                        ))
                        }
                        .id(workout.id)
                    }
                    }
                }
                ATHLTHLibraryLoadMoreButton(
                    shown: shownResults,
                    total: ATHLTHWorkoutAlphabetPage.remainingCount(
                        total: totalResults, startIndex: visibleStartIndex
                    )
                ) {
                    visibleLimit += ATHLTHLibraryPagination.pageSize
                }
                .onAppear {
                    guard visibleStartIndex + visibleLimit < totalResults else { return }
                    visibleLimit += ATHLTHLibraryPagination.pageSize
                }
                .id("workout-page-\(visibleStartIndex)-\(visibleLimit)")
            }
            .padding(.leading, usesPickerSourceTabs ? ATHLTHLibraryAlphabetLayout.leading : 18)
            .padding(.trailing, usesPickerSourceTabs
                ? ATHLTHLibraryAlphabetLayout.trailing
                : (alphabetIndex.targets.isEmpty ? 18 : 42))
            .padding(.vertical, usesPickerSourceTabs ? 16 : 18)
            .frame(maxWidth: .infinity)
        }
        // Always rebuild at the tapped letter. ScrollViewReader.scrollTo
        // may silently fail when the target is inside a lazy grid, even
        // when it belongs to the currently loaded 50 cards.
        .id(alphabetJumpRevision)
        .overlay(alignment: .trailing) {
            if !alphabetIndex.targets.isEmpty {
                ATHLTHExerciseAlphabetIndex(targets: alphabetIndex.targets) { target in
                    guard let index = alphabetIndex.startIndex(for: target) else {
                        return
                    }
                    visibleStartIndex = index
                    visibleLimit = ATHLTHLibraryPagination.pageSize
                    alphabetJumpRevision += 1
                }
                .padding(.trailing, usesPickerSourceTabs ? ATHLTHLibraryAlphabetLayout.indexInset : 6)
            }
        }
        .accessibilityIdentifier("athlth-workout-library-scroll")
        .navigationTitle(initialCategory?.title ?? ATHLTHLocalization.choose(
            english: "Workouts", norwegian: "Treningsøkter"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if unifiedScope != nil && onSelectPlanned == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingLibraryRunningBuilder = true
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Running workout", norwegian: "Løpeøkt"), systemImage: "figure.run")
                        }
                        Button {
                            showingLibraryWorkoutBuilder = true
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Strength / hybrid", norwegian: "Styrke / hybrid"), systemImage: "dumbbell")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Create workout", norwegian: "Lag treningsøkt"))
                }
            }
            if !usesPickerSourceTabs {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    searchExpanded.toggle()
                    if !searchExpanded { searchFocused = false }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(
                            query.isEmpty
                                ? ATHLTHPlanDesign.ink
                                : ATHLTHTheme.premiumGold
                        )
                        .frame(minWidth: 36, minHeight: 36)
                }
                .accessibilityLabel(
                    searchExpanded
                        ? ATHLTHLocalization.choose(
                            english: "Hide workout search",
                            norwegian: "Skjul søk etter treningsøkter"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Search workouts",
                            norwegian: "Søk etter treningsøkter"
                        )
                )
                .accessibilityIdentifier("athlth-workout-search-toggle")
            }
            }
        }
        .onChange(of: effectiveScope) { _, _ in
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
            // Preserve search field identity when switching library scope.
        }
        .onChange(of: pageFilterKey) { _, _ in
            // Filtering updates the rows but must NOT recreate their parent
            // ScrollView: its search TextField would resign first responder
            // after the first letter and dismiss the iOS keyboard.
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .sheet(isPresented: $showingLibraryRunningBuilder) {
            WorkoutTemplateBuilderView(draftContext: "library-running-workout", initialActivity: .running)
        }
        .sheet(isPresented: $showingLibraryWorkoutBuilder) {
            WorkoutTemplateBuilderView()
        }
        .sheet(isPresented: $showingExerciseFilter.keepingPresentedWhenInactive(scenePhase)) {
            ATHLTHWorkoutExerciseFilterSheet(
                selectedExercise: $selectedExerciseName,
                exerciseNames: availableExerciseNames
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $detailedWorkoutSource.keepingPresentedItemWhenInactive(scenePhase), onDismiss: {
            guard detailedWorkoutSource == nil else { return }
            if let source = detailAddAfterDismiss {
                detailAddAfterDismiss = nil
                chooseWorkoutForPlan(source)
            }
        }) { source in
            pickerWorkoutDetail(source)
                .presentationDetents([.large])
        }
        .sheet(item: $previewedWorkoutSource.keepingPresentedItemWhenInactive(scenePhase), onDismiss: {
            guard previewedWorkoutSource == nil else { return }
            if let pending = previewGoalAfterDismiss {
                previewGoalAfterDismiss = nil
                completePreviewGoal(pending.source, decision: pending.decision)
            }
        }) { source in
            let planned = source.workout
            let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: planned)
            ATHLTHWorkoutQuickTargetSheet(
                workoutName: planned.title,
                isRunning: planned.kind == .running,
                durationMinutes: planned.durationMinutes,
                partCount: blocks.count,
                workoutSteps: blocks,
                savingToLibrary: false
            ) { decision in
                previewGoalAfterDismiss = (source: source, decision: decision)
                previewedWorkoutSource = nil
            }
        }
        .sheet(
            isPresented: $showingPersonalizationQuestion.keepingPresentedWhenInactive(scenePhase),
            onDismiss: {
                guard !showingPersonalizationQuestion else { return }
                finishQuickGoalSelectionAfterDismissal()
            }
        ) {
            if let entry = pendingCatalogAddition {
                ATHLTHWorkoutQuickTargetSheet(
                    workoutName: entry.title,
                    isRunning: entry.plannedSession().kind == .running,
                    durationMinutes: entry.estimatedDurationMinutes,
                    partCount: entry.blocks.count,
                    workoutSteps: pendingTargetSteps,
                    savingToLibrary: false
                ) { decision in
                    pendingQuickGoalDecision = decision
                    showingPersonalizationQuestion = false
                }
            } else if let source = pendingRunningAddition {
                ATHLTHWorkoutQuickTargetSheet(
                    workoutName: source.title,
                    isRunning: true,
                    durationMinutes: source.estimatedDurationSeconds.map {
                        Int(($0 / 60).rounded(.up))
                    },
                    partCount: pendingTargetSteps.count,
                    workoutSteps: pendingTargetSteps,
                    savingToLibrary: false
                ) { decision in
                    pendingQuickGoalDecision = decision
                    showingPersonalizationQuestion = false
                }
            }
        }
        .sheet(isPresented: $showingCatalogPersonalization.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            guard !showingCatalogPersonalization else { return }
            pendingCatalogAddition = nil
        }) {
            if let entry = pendingCatalogAddition {
                NavigationStack {
                    ScrollView {
                        ATHLTHWorkoutRecipePreview(
                            title: entry.title,
                            summary: entry.summary,
                            category: entry.category,
                            symbol: entry.systemImage,
                            difficulty: entry.difficulty,
                            durationMinutes: entry.estimatedDurationMinutes,
                            blocks: catalogPersonalBlocks.isEmpty
                                ? ATHLTHWorkoutLibraryPersonalization.blankTargets(
                                    entry.blocks
                                ) : catalogPersonalBlocks,
                            onUpdateBlock: { index, updated in
                                guard catalogPersonalBlocks.indices.contains(index) else {
                                    return
                                }
                                catalogPersonalBlocks[index] = updated
                            }
                        )
                        .padding(18)
                    }
                    .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                    .navigationTitle(ATHLTHLocalization.choose(
                        english: "Personal targets", norwegian: "Personlige øktmål"
                    ))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ATHLTHLocalization.choose(
                                english: "Cancel", norwegian: "Avbryt"
                            )) {
                                showingCatalogPersonalization = false
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(ATHLTHLocalization.choose(
                                english: "Save and add", norwegian: "Lagre og legg til"
                            )) {
                                persistCatalogTargets(entry, blocks: catalogPersonalBlocks)
                                addCatalogToPlan(entry, blocks: catalogPersonalBlocks)
                                showingCatalogPersonalization = false
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingRunningPersonalization.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            guard !showingRunningPersonalization else { return }
            pendingRunningAddition = nil
        }) {
            if let source = pendingRunningAddition {
                ATHLTHTrainIntervalComposerView(initial: personalRunningTemplate(source)) { personalized in
                    guard ATHLTHRunningPrivateWorkoutStore.save(
                        userID: session.profile.userID, source: source, customized: personalized
                    ) else { return }
                    ATHLTHWorkoutUserTargetsStore.reset(
                        userID: session.profile.userID.uuidString, workoutID: source.id
                    )
                    addRunningToPlan(source)
                    showingRunningPersonalization = false
                }
            }
        }
        .onAppear {
            // Show the library immediately; workout-history disk reads can
            // follow after first layout rather than blocking the first frame.
            displayMode = .load(userID: session.profile.userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: session.profile.userID)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            libraryViewWidth = width
        }
        .onChange(of: session.profile.userID) { _, userID in
            displayMode = .load(userID: userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: userID)
        }
        .onChange(of: displayMode) { _, mode in
            mode.save(userID: session.profile.userID)
        }
        .onChange(of: preferredColumns) { _, value in
            ATHLTHLibraryColumnPreference.save(value, userID: session.profile.userID)
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { _ in
            guard onSelectPlanned == nil else { return }
            // Account saves can emit several notifications during selection.
            // Coalesce them so each tap does not synchronously re-read history.
            pendingHistoryRefresh?.cancel()
            pendingHistoryRefresh = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                loadHistory()
            }
        }
        .onDisappear {
            pendingHistoryRefresh?.cancel()
        }
        .task(id: session.profile.userID) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            loadHistory()
        }
        .task(id: query) {
            if query.isEmpty {
                committedQuery = ""
            } else {
                // Coalesce rapid keystrokes; the text field itself is never
                // delayed and cancellation avoids stale search updates.
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { return }
                committedQuery = query
            }
        }
        .task {
            async let workoutRefresh: Void =
                catalog.refresh()
            async let favoriteRefresh: Void =
                favorites.refresh()
            _ = await (
                workoutRefresh,
                favoriteRefresh
            )
        }
        .refreshable {
            async let workoutRefresh: Void =
                catalog.refresh(force: true)
            async let favoriteRefresh: Void =
                favorites.refresh(force: true)
            _ = await (
                workoutRefresh,
                favoriteRefresh
            )
        }
        }
        .background(
            ATHLTHPremiumCanvas(accent: ATHLTHPlanDesign.accent.opacity(0.16))
        )
    }

    // Isolate heterogeneous, single-row filter views before LazyVStack
    // builds its generic content metadata. Keep lazy grids, bindings, and
    // conditional row presence unchanged.
    private var librarySearchBar: AnyView {
        AnyView(
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                TextField(
                    ATHLTHLocalization.choose(
                        english: "Search workouts",
                        norwegian: "Søk etter treningsøkter"
                    ),
                    text: $query
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("athlth-workout-text-search")

                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Clear search",
                        norwegian: "Tøm søket"
                    ))
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(
                ATHLTHPlanDesign.surface,
                in: RoundedRectangle(cornerRadius: 16)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        ATHLTHTheme.premiumGold.opacity(0.20),
                        lineWidth: 1
                    )
            }
            .onAppear { searchFocused = true }
        )
    }

    private var pickerSourceHeader: AnyView {
        AnyView(
            HStack(spacing: 10) {
                ATHLTHLibrarySourcePicker(
                    selection: pickerSourceSelection,
                    athlthTitle: ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
                )
            }
        )
    }

    private func libraryDisplayHeader(totalResults: Int) -> AnyView {
        AnyView(
            HStack(spacing: 9) {
                if usesPickerSourceTabs {
                    Text(ATHLTHLocalization.choose(english: "View", norwegian: "Visning"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                } else if initialCategory != .running {
                    Text(ATHLTHLocalization.choose(
                        english: "\(totalResults) workouts",
                        norwegian: "\(totalResults) økter"
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if initialCategory == .running && !publicOnly && effectiveScope == nil {
                    Button {
                        favoritesOnly.toggle()
                    } label: {
                        filterChip(
                            ATHLTHLocalization.choose(
                                english: "Favorites", norwegian: "Favoritter"
                            ),
                            systemImage: "star.fill",
                            selected: favoritesOnly
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(
                        favoritesOnly ? [.isSelected] : []
                    )
                    .accessibilityIdentifier("athlth-workout-filter-favorites")
                    Button {
                        mineOnly.toggle()
                    } label: {
                        filterChip(
                            ATHLTHLocalization.choose(
                                english: "Mine", norwegian: "Mine"
                            ),
                            systemImage: "person.crop.circle",
                            selected: mineOnly
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(
                        mineOnly ? [.isSelected] : []
                    )
                    .accessibilityIdentifier("athlth-workout-filter-mine")
                }
                Spacer(minLength: 4)
                if usesPickerSourceTabs {
                    Button {
                        searchExpanded.toggle()
                        if !searchExpanded { searchFocused = false }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Search workouts", norwegian: "Søk etter treningsøkter"
                    ))
                    .accessibilityIdentifier("athlth-workout-search-toggle")
                }
                ATHLTHLibraryDisplayPicker(
                    selection: $displayMode,
                    columns: $preferredColumns,
                    additionalMenuContent: { workoutDiscoveryMenu },
                    additionalFilterCount: workoutRefinementCount
                )
            }
            .frame(minHeight: 44)
        )
    }

    private var libraryCategoryFilters: AnyView {
        AnyView(
            HStack(spacing: 8) {
                // Match the exercise library: the selected parent stays
                // pinned while the athlete scrolls its dependent filters.
                if initialCategory == nil && selectedCategory != "All" {
                    libraryActivityChip(selectedCategory, pinned: true)
                        .fixedSize(horizontal: true, vertical: false)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        if unifiedScope == nil && !publicOnly && !usesPickerSourceTabs {
                            Button {
                                favoritesOnly.toggle()
                            } label: {
                                filterChip(
                                    ATHLTHLocalization.choose(english: "Favorites", norwegian: "Favoritter"),
                                    systemImage: "star.fill", selected: favoritesOnly
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(favoritesOnly ? [.isSelected] : [])
                            .accessibilityIdentifier("athlth-workout-filter-favorites")

                            Button {
                                mineOnly.toggle()
                            } label: {
                                filterChip(
                                    ATHLTHLocalization.choose(english: "Mine", norwegian: "Mine"),
                                    systemImage: "person.crop.circle", selected: mineOnly
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(mineOnly ? [.isSelected] : [])
                            .accessibilityIdentifier("athlth-workout-filter-mine")
                        }
                        if isStrengthScope {
                            strengthMuscleFilterChips
                        } else if isRunningScope {
                            runningTypeFilterChips
                        } else if selectedCategory != "All" || initialCategory != nil {
                            durationFilterChips
                        } else if initialCategory == nil {
                            ForEach(categories.filter { activityScope != .other || $0 != "Running" }, id: \.self) { category in
                                libraryActivityChip(category)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                    // End spacing scrolls with the chips; it is not a
                    // fixed blank wall alongside the alphabet index.
                    .padding(.trailing, 42)
                }
                .id(selectedCategory)
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 62 : 48)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Workout activity and muscle filters", norwegian: "Treningsform og muskelgruppefiltre"
            ))
        )
    }

    private func libraryActivityChip(_ category: String, pinned: Bool = false) -> some View {
        let selected = selectedCategory == category
        return Button {
            selectedCategory = ATHLTHLibraryFilterLayout.toggled(selectedCategory, category, all: "All")
            clearStrengthFilters()
            selectedMuscleFocus = "all"
            selectedRunningType = nil
        } label: {
            HStack(spacing: 6) {
                if pinned {
                    Image(systemName: ATHLTHPlannedWorkoutType(rawValue: category.lowercased())?.symbol ??
                          (category == "Recovery" ? "heart" : "figure.mixed.cardio"))
                }
                Text(ATHLTHWorkoutLibraryCategoryLabel.title(category))
                if pinned {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .athlthLibraryFilterChrome(selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("athlth-workout-category-" + category.lowercased())
        .accessibilityHint(pinned ? ATHLTHLocalization.choose(
            english: "Clear activity and related filters", norwegian: "Fjern treningsform og tilhørende filtre"
        ) : "")
    }

    @ViewBuilder
    private var strengthMuscleFilterChips: some View {
        ForEach(strengthMuscleChoices, id: \.self) { muscle in
            let selected = selectedStrengthMuscles.contains(muscle)
            Button {
                toggleStrengthMuscle(muscle)
            } label: {
                ATHLTHExerciseMuscleFilterLabel(
                    title: exerciseLibrary.localizedBodyPartTitle(muscle),
                    value: muscle, selected: selected
                )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityIdentifier("athlth-workout-muscle-" + muscle.lowercased())
        }

        // Retain the existing home-workout metadata filter in general browsing.
        if initialCategory == nil {
            Button {
                selectedMuscleFocus = selectedMuscleFocus == "home" ? "all" : "home"
            } label: {
                filterChip(focusName("home"), systemImage: "house", selected: selectedMuscleFocus == "home")
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selectedMuscleFocus == "home" ? [.isSelected] : [])
        }
    }

    private var workoutRefinementCount: Int {
        [selectedStrengthStyle != nil, selectedExerciseName != nil,
         selectedWorkoutDuration != .any, selectedWorkoutLevel != "all",
         selectedDiscoverySort != .alphabetical].filter { $0 }.count
    }

    // Extend the shared display picker's existing ellipsis, rather than
    // introducing another filter row or another overflow button.
    private var workoutDiscoveryMenu: AnyView {
        AnyView(
            Group {
                if isStrengthScope {
                Menu {
                    Button(ATHLTHLocalization.choose(english: "All formats", norwegian: "Alle øktformer"),
                           systemImage: selectedStrengthStyle == nil ? "checkmark" : "square.grid.2x2") {
                        selectedStrengthStyle = nil
                    }
                    ForEach([WorkoutBlockGroupKind.superset, .circuit, .emom, .amrap], id: \.self) { style in
                        Button(style.title, systemImage: selectedStrengthStyle == style ? "checkmark" : style.symbol) {
                            selectedStrengthStyle = selectedStrengthStyle == style ? nil : style
                        }
                    }
                } label: {
                    Label(selectedStrengthStyle?.title ?? ATHLTHLocalization.choose(
                        english: "Workout format", norwegian: "Format"), systemImage: "square.stack")
                }
                }
                Button {
                    showingExerciseFilter = true
                } label: {
                    Label(selectedExerciseName ?? ATHLTHLocalization.choose(
                        english: "Exercise", norwegian: "Øvelse"), systemImage: "dumbbell")
                }
                Menu {
                    ForEach(ATHLTHWorkoutDiscoveryFilter.Duration.allCases) { duration in
                        Button(duration.title, systemImage: selectedWorkoutDuration == duration ? "checkmark" : "clock") {
                            selectedWorkoutDuration = selectedWorkoutDuration == duration ? .any : duration
                        }
                    }
                } label: {
                    Label(selectedWorkoutDuration.title, systemImage: "clock")
                }
                if isStrengthScope {
                Menu {
                    ForEach(strengthLevels, id: \.self) { level in
                        Button(levelName(level), systemImage: selectedWorkoutLevel == level ? "checkmark" : "slider.horizontal.3") {
                            selectedWorkoutLevel = ATHLTHLibraryFilterLayout.toggled(selectedWorkoutLevel, level, all: "all")
                        }
                    }
                } label: {
                    Label(levelName(selectedWorkoutLevel), systemImage: "slider.horizontal.3")
                }
                }
                Menu {
                    ForEach(DiscoverySort.allCases) { sort in
                        Button(sort.title, systemImage: selectedDiscoverySort == sort ? "checkmark" : "arrow.up.arrow.down") {
                            selectedDiscoverySort = sort
                        }
                    }
                } label: {
                    Label(selectedDiscoverySort.title, systemImage: "arrow.up.arrow.down")
                }
                if workoutRefinementCount > 0 {
                    Button(ATHLTHLocalization.choose(english: "Clear extra filters", norwegian: "Nullstill ekstra filtre"),
                           systemImage: "arrow.counterclockwise") {
                        clearStrengthRefinements()
                    }
                }
            }
        )
    }

    // Activity-specific chips use the same chrome and selection behaviour as
    // strength muscles. Extra discovery controls live in the shared ellipsis.
    @ViewBuilder
    private var runningTypeFilterChips: some View {
        ForEach(RunningWorkoutType.allCases) { type in
            let selected = selectedRunningType == type
            Button {
                selectedRunningType = selected ? nil : type
            } label: {
                filterChip(type.title, systemImage: type.systemImage, selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityIdentifier("athlth-workout-running-type-" + type.rawValue)
        }
    }

    @ViewBuilder
    private var durationFilterChips: some View {
        ForEach(ATHLTHWorkoutDiscoveryFilter.Duration.allCases.filter { $0 != .any }) { duration in
            let selected = selectedWorkoutDuration == duration
            Button {
                selectedWorkoutDuration = selected ? .any : duration
            } label: {
                filterChip(duration.title, systemImage: "clock", selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityIdentifier("athlth-workout-duration-" + duration.rawValue)
        }
    }

    private var libraryColumns: [GridItem] {
        ATHLTHLibraryResponsiveLayout.columns(
            mode: displayMode,
            width: libraryViewWidth,
            reservedHorizontalSpace: usesPickerSourceTabs ? ATHLTHLibraryAlphabetLayout.reservedHorizontalSpace :
                (initialCategory == nil || initialCategory == .running ? 36 : 60),
            accessibilityText: dynamicTypeSize.isAccessibilitySize,
            preferredMinimumCardWidth: usesPickerSourceTabs ? 0 : (preferredColumns == 3 ? 104 : 145),
            preferredColumns: preferredColumns
        )
    }

    // Read-only presentation projection of the actual saved workout.
    // Its original ID and authored targets remain in the account store.
    private func ownedWorkoutPresentation(_ workout: PlannedSession) -> WorkoutTemplateCatalogEntry {
        WorkoutTemplateCatalogEntry(
            id: workout.id, slug: "personal-" + workout.id.uuidString,
            title: workout.title, summary: workout.notes ?? "",
            category: ATHLTHUnifiedActivityProfile.category(for: workout),
            difficulty: "", estimatedDurationMinutes: workout.durationMinutes,
            tags: [], sourceLabel: nil, sourceURL: nil,
            blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout), sortOrder: 0
        )
    }

    /// Both the row plus and the fixed detail footer use the existing selection
    /// pipeline, including first-use goals and preservation of source identity.
    private func chooseWorkoutForPlan(_ source: SelectedWorkoutSource) {
        switch source {
        case .catalog(let entry):
            chooseCatalogForPlan(entry)
        case .running(let workout):
            chooseRunningForPlan(workout)
        case .saved(let workout):
            if initialCategory != nil {
                previewedWorkoutSource = .saved(workout)
            } else {
                onSelectPlanned?(workout)
            }
        }
    }

    private func pickerWorkoutDetail(_ source: SelectedWorkoutSource) -> some View {
        let planned = source.workout
        let entry: WorkoutTemplateCatalogEntry
        let blocks: [WorkoutTemplateBlock]
        switch source {
        case .catalog(let recipe):
            entry = recipe
            blocks = personalCatalogBlocks(recipe)
        case .running(let workout):
            entry = ownedWorkoutPresentation(planned)
            let personal = personalRunningTemplate(workout).plannedSession()
            let base = ATHLTHUnifiedWorkout.editorBlocks(from: personal)
            blocks = workout.isBuiltIn
                ? (ATHLTHWorkoutUserTargetsStore.load(
                    userID: session.profile.userID.uuidString,
                    workoutID: workout.id, original: base
                  ) ?? base)
                : base
        case .saved(let workout):
            entry = ownedWorkoutPresentation(workout)
            blocks = entry.blocks
        }
        return NavigationStack {
            ScrollView {
                ATHLTHWorkoutRecipePreview(
                    title: entry.title, summary: entry.summary,
                    category: entry.category, symbol: entry.systemImage,
                    difficulty: entry.difficulty,
                    durationMinutes: entry.estimatedDurationMinutes,
                    blocks: blocks
                )
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Workout", norwegian: "Treningsøkt"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake")) {
                        detailedWorkoutSource = nil
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    guard detailAddAfterDismiss == nil else { return }
                    detailAddAfterDismiss = source
                    detailedWorkoutSource = nil
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Add workout", norwegian: "Legg til treningsøkt"
                    ), systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .accessibilityIdentifier("workout-picker-detail-add")
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(ATHLTHPlanDesign.canvas)
            }
        }
    }

    /// A saved recipe in the picker is a metadata-only card. Resolving its
    /// workout blocks/targets happens only after tapping the actual recipe.
    private func pickerSavedTile(_ workout: PlannedSession) -> some View {
        let entry = WorkoutTemplateCatalogEntry(
            id: workout.id, slug: "personal-" + workout.id.uuidString,
            title: workout.title, summary: workout.notes ?? "",
            category: workout.workoutCategory ?? workout.kind.rawValue,
            difficulty: "", estimatedDurationMinutes: workout.durationMinutes,
            tags: [], sourceLabel: nil, sourceURL: nil, blocks: [], sortOrder: 0
        )
        return ZStack(alignment: .topTrailing) {
            Button {
                detailedWorkoutSource = .saved(workout)
            } label: {
                ATHLTHWorkoutCatalogTile(
                    entry: entry, catalogRevision: catalog.contentRevision,
                    compact: displayMode == .grid, includePreview: false, history: nil,
                    blockCountOverride: workout.workoutBlocks?.count,
                    artworkSceneOverride: ATHLTHPlanWorkoutArtwork.libraryScene(
                        category: entry.category, title: workout.title,
                        blocks: workout.workoutBlocks ?? []
                    ),
                    distanceLabelOverride: ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(
                        category: entry.category, blocks: workout.resolvedWorkoutBlocks,
                        explicitKilometers: workout.targetDistanceKilometers)
                )
            }
            .buttonStyle(.plain)
            LibraryFavoriteButton(kind: .workout, itemID: workout.id.uuidString,
                title: workout.title, subtitle: workout.kind.title, icon: workout.kind.systemImage)
                .padding(12)
        }
        .modifier(PickerWorkoutAddAction(
            enabled: true,
            compact: displayMode == .grid,
            action: { chooseWorkoutForPlan(.saved(workout)) }
        ))
    }

    private func ownedWorkoutTile(_ workout: PlannedSession, usesInspector: Bool) -> some View {
        let entry = ownedWorkoutPresentation(workout)
        return ZStack(alignment: .topTrailing) {
            Group {
                if usesInspector {
                    Button { inspectedWorkoutSource = .saved(workout) } label: {
                        ownedWorkoutLabel(workout, entry: entry)
                    }
                } else {
                    NavigationLink {
                        savedWorkoutDetail(workout)
                    } label: {
                        ownedWorkoutLabel(workout, entry: entry)
                    }
                }
            }
            .buttonStyle(.plain)
            LibraryFavoriteButton(
                kind: .workout, itemID: workout.id.uuidString,
                title: workout.title, subtitle: workout.kind.title,
                icon: workout.kind.systemImage
            )
            .padding(12)
        }
        .contextMenu {
            Button(role: .destructive) {
                if inspectedWorkoutSource?.id == SelectedWorkoutSource.saved(workout).id {
                    inspectedWorkoutSource = nil
                }
                session.deleteSavedWorkoutTemplate(workout.id)
            } label: {
                Label(ATHLTHLocalization.choose(english: "Delete", norwegian: "Slett"), systemImage: "trash")
            }
        }
    }

    private func ownedWorkoutLabel(_ workout: PlannedSession, entry: WorkoutTemplateCatalogEntry) -> some View {
                ATHLTHWorkoutCatalogTile(
                    entry: entry,
                    catalogRevision: catalog.contentRevision,
                    compact: displayMode == .grid,
                    includePreview: false,
                    history: ATHLTHLibraryWorkoutHistory.savedWorkout(
                        id: workout.id, completions: ownedCompletionHistory
                    ),
                    distanceLabelOverride: ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(
                        category: entry.category, blocks: entry.blocks,
                        explicitKilometers: workout.targetDistanceKilometers)
                )
    }

    private func savedWorkoutDetail(_ workout: PlannedSession) -> some View {
        let entry = ownedWorkoutPresentation(workout)
        return ScrollView {
            ATHLTHWorkoutRecipePreview(
                title: workout.title, summary: workout.notes ?? "",
                category: entry.category, symbol: entry.systemImage,
                difficulty: entry.difficulty,
                durationMinutes: workout.durationMinutes, blocks: entry.blocks
            )
            .padding(18)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(workout.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func inspectorDetail(_ source: SelectedWorkoutSource) -> some View {
        switch source {
        case .catalog(let entry):
            WorkoutTemplateDetailView(entry: entry)
        case .running(let workout):
            RunningWorkoutDetailView(workout: workout, selectionTitle: nil,
                                     onSelect: nil, onStart: onStartRunning)
        case .saved(let workout):
            savedWorkoutDetail(workout)
        }
    }

    private func catalogTile(_ entry: WorkoutTemplateCatalogEntry) -> some View {
        ATHLTHWorkoutCatalogTile(
            entry: entry,
            catalogRevision: catalog.contentRevision,
            compact: displayMode == .grid,
            // Browse cards stay concise across Offentlig, Mine and Favoritter.
            // Workout steps are presented only after opening a workout.
            includePreview: false,
            history: onSelectPlanned == nil ? catalogHistoryIndex[entry.id] : nil,
            distanceLabelOverride: catalog.libraryDistanceLabel(entry)
        )
        .equatable()
    }

    private func runningTile(_ workout: RunningWorkoutTemplate) -> some View {
        let entry = WorkoutTemplateCatalogEntry(
            id: workout.id, slug: "running-" + workout.id.uuidString,
            title: workout.title, summary: workout.summary,
            category: "running", difficulty: "",
            estimatedDurationMinutes: workout.estimatedDurationSeconds.map {
                Int(($0 / 60).rounded(.up))
            },
            tags: [workout.type.rawValue], sourceLabel: nil, sourceURL: nil,
            blocks: [], sortOrder: 0
        )
        return ATHLTHWorkoutCatalogTile(
            entry: entry, catalogRevision: catalog.contentRevision,
            compact: displayMode == .grid, includePreview: false,
            history: runningHistoryIndex[workout.id],
            blockCountOverride: workout.blocks.count,
            subtitleOverride: workout.type.title,
            distanceLabelOverride: ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(
                category: entry.category, blocks: workout.plannedSession().resolvedWorkoutBlocks)
        )
    }

    private func filterChip(
        _ title: String,
        systemImage: String?,
        selected: Bool
    ) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
            }

            Text(title)
        }
        .athlthLibraryFilterChrome(selected: selected)
    }
}

/// Picker-only action. The grid reserves a footer so the add button never
/// covers metadata; the list keeps it underneath the independent favorite.
private struct PickerWorkoutAddAction: ViewModifier {
    let enabled: Bool
    let compact: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .frame(minHeight: compact ? nil : 120, alignment: .top)
                .padding(.bottom, compact ? 48 : 0)
                .background(
                    Color.white.opacity(0.86),
                    in: RoundedRectangle(cornerRadius: compact ? 20 : 22)
                )
                .overlay(alignment: .bottomTrailing) {
                    Button(action: action) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 36, height: 36)
                            .background(ATHLTHTheme.accentSoft, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Add workout", norwegian: "Legg til treningsøkt"
                    ))
                    .accessibilityIdentifier("workout-picker-row-add")
                    .padding(.trailing, 10)
                    .padding(.bottom, 8)
                }
        } else {
            content
        }
    }
}

/// Offer an optional personal copy on first use in both Simple and Advanced.
/// The athlete can still add the original structure without target overrides.
enum ATHLTHWorkoutFirstUsePolicy {
    static func asksForTargets(advanced: Bool, hasPersonalCopy: Bool) -> Bool {
        !hasPersonalCopy
    }
}

/// Personalize a catalogue workout without discarding its prescription.
/// Time, repetitions and AUTHOR-PRESCRIBED heart-rate zones are workout
/// structure. Athlete-specific pace, weights and RPE should be selected
/// separately. Previously, unlabelled authored Z1–Z5 targets were silently
/// erased when added from the library, leaving the copied workout text-only.
enum ATHLTHWorkoutLibraryPersonalization {
    static func blankTargets(_ blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        // Every ATHLTH/Mine/Quick Train library addition receives the same
        // deterministic recovery, including copies predating the new schema.
        blocks.recoveringLegacyStructuredTargets().map { original in
            var block = original
            block.targetPaceSecondsPerKilometer = nil
            block.targetPaceMaxSecondsPerKilometer = nil
            block.treadmillInclinePercent = ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) ? 0 : nil
            if ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) { block.isIndoor = true }
            // Retain structured targetHeartRateZone and percent bounds even
            // for catalogues that do not use sourceIntensityZoneLabel.
            // These are relative intensity prescriptions, not personal BPM.
            // Author-prescribed intensity/RIR and source load advice are
            // protocol data, not individual measurements. Removing them
            // would reproduce the text-only library bug on personal copies.
            block.targetWeightKilograms = nil
            return block
        }
    }
}

struct WorkoutTemplateDetailView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    let entry: WorkoutTemplateCatalogEntry

    @State private var advancedMode = false
    @State private var showingWorkout = false
    @State private var showingLaunchSelection = false
    @State private var pendingLaunchWorkout: PlannedSession?
    @State private var showingEditor = false
    @State private var askingForPersonalTargets = false
    @State private var detailQuickGoalDecision: ATHLTHWorkoutGoalSheetDecision?
    @State private var editingPersonalTargets = false
    @State private var personalBlocks: [WorkoutTemplateBlock]?
    @State private var activePersonalBlocks: [WorkoutTemplateBlock]?
    @State private var showingResetConfirmation = false
    @State private var originalCompletions: [StructuredWorkoutCompletion] = []
    @State private var preparedShare: MessageShareDraft?
    @State private var shareError: String?
    @State private var personalOptions = ATHLTHWorkoutPersonalOptions()
    @State private var audioCoachDraft = AudioCoachDraft()
    @State private var showingPersonalAudioCoach = false
    @State private var showingPersonalSpotify = false

    private var hasActiveWorkout: Bool {
        phoneWorkout.active != nil ||
        strengthWorkout.activeWorkout != nil ||
        watchConnection.hasActiveWatchWorkout ||
        ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var accountKey: String {
        String(describing: session.profile.userID)
    }

    private var libraryDisplayBlocks: [WorkoutTemplateBlock] {
        ATHLTHWorkoutLibraryPersonalization.blankTargets(entry.blocks)
    }

    private var displayedBlocks: [WorkoutTemplateBlock] {
        activePersonalBlocks ?? libraryDisplayBlocks
    }

    /// One immutable launch snapshot; toggling saved personal settings while
    /// a workout is open can never alter the active recording prescription.
    private func prepareLibraryLaunch(
        blocks: [WorkoutTemplateBlock],
        options: ATHLTHWorkoutPersonalOptions,
        choice: ATHLTHLibraryWorkoutStartChoice
    ) {
        guard !hasActiveWorkout else { return }
        var planned = entry.plannedSession(useOriginalID: true)
        planned.workoutBlocks = choice == .withoutPersonalSettings ? blocks : options.applyingStepSongs(to: blocks)
        if choice != .withoutPersonalSettings {
            if let coach = options.audioCoachConfiguration {
                planned.audioCoachConfiguration = coach
            }
            if let playlist = options.spotifyPlaylist {
                planned.spotifyPlaylist = playlist
            }
            if let autoplay = options.spotifyAutoplayOnStart {
                planned.spotifyAutoplayOnStart = autoplay
            }
            if let track = options.spotifyIntervalTrack {
                planned.spotifyIntervalTrack = track
            }
        }
        let report = ATHLTHWorkoutExerciseBinding.bind(
            &planned, library: exerciseLibrary.allExercises
        )
        guard report.isReady else {
            shareError = tr(
                "Resolve library exercises before starting: ",
                "Koble øvelsene til biblioteket før start: "
            ) + report.unresolved.prefix(4).joined(separator: ", ")
            return
        }
        pendingLaunchWorkout = planned
        showingLaunchSelection = false
    }

    private var heroImageName: String {
        switch entry.category {
        case "running": return "ATHLTHHillRun"
        case "strength": return "StrengthQuickHero"
        case "walking": return "GoalWalking"
        default: return "TrainHero"
        }
    }

    private var heroMetadata: String {
        var parts: [String] = [
            tr("\(entry.blocks.count) steps", "\(entry.blocks.count) deler")
        ]
        if let minutes = entry.estimatedDurationMinutes {
            parts.append("~\(minutes) min")
        }
        parts.append(entry.difficulty)
        return parts.joined(separator: "  ·  ")
    }

    private func reloadPersonalTargets() {
        activePersonalBlocks = ATHLTHWorkoutUserTargetsStore.load(
            userID: accountKey, workoutID: entry.id, original: libraryDisplayBlocks
        )
    }

    private func saveTargets(_ blocks: [WorkoutTemplateBlock]) {
        guard ATHLTHWorkoutUserTargetsStore.save(
            userID: accountKey, workoutID: entry.id,
            original: libraryDisplayBlocks, customized: blocks
        ) else {
            shareError = tr(
                "Personal targets could not be saved.",
                "Kunne ikke lagre personlige mål."
            )
            return
        }
        reloadPersonalTargets()
        editingPersonalTargets = false
    }

    private func reloadPersonalOptions() {
        personalOptions = ATHLTHWorkoutPersonalOptionsStore.load(
            userID: accountKey, workoutID: entry.id
        )
    }

    private func openPersonalAudioCoach() {
        var draft = AudioCoachDraft()
        draft.load(from: settings, standardActivity: ATHLTHCoachStandardActivity.resolve(for: entry.plannedSession()), usingPreferred: true)
        if let saved = personalOptions.audioCoachConfiguration {
            draft.load(configuration: saved)
        }
        audioCoachDraft = draft
        showingPersonalAudioCoach = true
    }

    private var workoutOptionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("Workout settings", "Innstillinger for økten"),
                  systemImage: "slider.horizontal.3")
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)

            Button(action: openPersonalAudioCoach) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Audio Coach").font(.subheadline.weight(.semibold))
                        Text(personalOptions.audioCoachConfiguration == nil
                            ? tr("Standard settings", "Standardinnstillinger")
                            : tr("Customized for workout", "Tilpasset denne økten"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            Button { showingPersonalSpotify = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "music.note")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Spotify").font(.subheadline.weight(.semibold))
                        Text(personalOptions.spotifyPlaylist?.name ??
                             personalOptions.spotifyIntervalTrack?.title ??
                             tr("Choose playlist or interval song",
                                "Velg spilleliste eller intervallsang"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            Button { showingEditor = true } label: {
                Label(
                    tr("Other settings and complete workout editing",
                       "Andre innstillinger og full øktredigering"),
                    systemImage: "square.on.square"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .athlthPlanCard(radius: 20)
        .accessibilityIdentifier("athlth-workout-settings")
    }

    private func resetPersonalTargets() {
        ATHLTHWorkoutUserTargetsStore.reset(
            userID: accountKey, workoutID: entry.id
        )
        ATHLTHWorkoutPersonalOptionsStore.reset(
            userID: accountKey, workoutID: entry.id
        )
        activePersonalBlocks = nil
        personalBlocks = nil
        personalOptions = .init()
    }

    private func shareOriginalWorkout() {
        // Never send private pace, load or heart-rate preferences to a friend.
        do {
            var original = entry.plannedSession()
            original.workoutBlocks = libraryDisplayBlocks
            preparedShare = try ATHLTHShareDraftFactory.workout(
                original,
                library: exerciseLibrary.allExercises,
                ownerID: session.profile.userID
            )
        } catch {
            shareError = error.localizedDescription
        }
    }

    private func finishDetailGoalSelection() {
        let decision = detailQuickGoalDecision
        detailQuickGoalDecision = nil
        switch decision {
        case .continueWith(let goal):
            guard goal != .none else { return }
            let targets = ATHLTHWorkoutQuickGoalApplier.apply(
                goal, to: displayedBlocks
            )
            saveTargets(targets)
        case .advanced:
            personalBlocks = displayedBlocks
            editingPersonalTargets = true
        case .cancel, .none:
            break
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                QuickTrainingHeroCard(
                    imageName: heroImageName,
                    title: entry.title,
                    subtitle: entry.summary,
                    icon: entry.systemImage,
                    height: 205,
                    eyebrow: entry.localizedCategoryTitle.uppercased(),
                    metadata: heroMetadata
                )

                HStack(spacing: 10) {
                    Button {
                        askingForPersonalTargets = true
                    } label: {
                        Label(
                            activePersonalBlocks == nil
                                ? tr("Save my settings", "Lagre mine innstillinger")
                                : tr("Edit my settings", "Juster mine innstillinger"),
                            systemImage: "scope"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 8)

                    if activePersonalBlocks != nil ||
                       personalOptions != ATHLTHWorkoutPersonalOptions() {
                        Label(tr("Private to you", "Kun synlig for deg"),
                              systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                }
                .padding(.horizontal, 3)

                ATHLTHWorkoutRecipePreview(
                    title: entry.title,
                    summary: entry.summary,
                    category: entry.category,
                    symbol: entry.systemImage,
                    difficulty: entry.difficulty,
                    durationMinutes: entry.estimatedDurationMinutes,
                    blocks: displayedBlocks,
                    compactDetailLayout: true,
                    detailAdvancedMode: $advancedMode,
                    onUpdateBlock: { index, updated in
                        var personalized = displayedBlocks
                        guard personalized.indices.contains(index) else { return }
                        personalized[index] = updated
                        saveTargets(personalized)
                    }
                )

                ATHLTHWorkoutWorkSpeedEditor(blocks: displayedBlocks) { edited in
                    saveTargets(edited)
                }

                workoutOptionsCard

                if let original = ATHLTHZonedPlanLibrary
                    .workout(forCatalogSlug: entry.slug) {
                    ATHLTHZonedWorkoutGuidanceCard(workout: original)
                }

                ATHLTHLastWorkoutHistoryCard(summary:
                    ATHLTHLibraryWorkoutHistory.catalogOriginal(
                        id: entry.id, completions: originalCompletions
                    )
                )

                if let source = entry.sourceLabel {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.seal")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source)
                                .font(.subheadline.weight(.semibold))
                            if entry.tags.contains("hyrox") {
                                Text(tr(
                                    "Race loads vary by division. Confirm the load before starting.",
                                    "Belastningen varierer med klasse. Kontroller konkurransevekten før start."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(15)
                    .athlthPlanCard(radius: 19)
                }

                if hasActiveWorkout {
                    Label(tr(
                        "Finish your active workout before starting another.",
                        "Fullfør økten som pågår før du starter en ny."
                    ), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .padding(18)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Workout", "Treningsøkt"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { advancedMode.toggle() } label: {
                    Label(advancedMode ? tr("Hide details", "Skjul detaljer") : tr("Show details", "Vis detaljer"),
                          systemImage: advancedMode ? "chevron.up" : "list.bullet")
                }
                .accessibilityIdentifier("workout-recipe-details")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showingEditor = true
                    } label: {
                        Label(tr("Customize a copy", "Tilpass en kopi"),
                              systemImage: "square.on.square")
                    }
                    Button(action: shareOriginalWorkout) {
                        Label(tr("Send to user", "Send til bruker"),
                              systemImage: "person.crop.circle.badge.plus")
                    }
                    Button {
                        showingResetConfirmation = true
                    } label: {
                        Label(tr("Reset personal targets", "Nullstill"),
                              systemImage: "arrow.counterclockwise")
                    }
                    .disabled(activePersonalBlocks == nil &&
                              personalOptions == ATHLTHWorkoutPersonalOptions())
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tr("Workout actions", "Økthandlinger"))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                guard !hasActiveWorkout else { return }
                pendingLaunchWorkout = nil
                showingLaunchSelection = true
            } label: {
                Label(tr("Start workout", "Start økt"), systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accentDeep)
            .disabled(hasActiveWorkout)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(ATHLTHPlanDesign.canvas)
        }
        .sheet(
            isPresented: $showingLaunchSelection,
            onDismiss: {
                // Never stack a full-screen workout over a closing sheet.
                // Begin only after the deliberate launch choice is dismissed.
                if pendingLaunchWorkout != nil {
                    showingWorkout = true
                }
            }
        ) {
            ATHLTHLibraryWorkoutLaunchSheet(
                title: entry.title,
                summary: entry.summary,
                category: entry.category,
                symbol: entry.systemImage,
                difficulty: entry.difficulty,
                durationMinutes: entry.estimatedDurationMinutes,
                originalBlocks: libraryDisplayBlocks,
                savedBlocks: activePersonalBlocks,
                savedOptions: personalOptions
            ) { blocks, options, choice in
                prepareLibraryLaunch(
                    blocks: blocks, options: options,
                    choice: choice
                )
            }
        }
        .sheet(isPresented: $showingPersonalAudioCoach) {
            NavigationStack {
                ScrollView {
                    PerWorkoutAudioCoachView(
                        draft: $audioCoachDraft,
                        showRouteOptions: entry.plannedSession().routeID != nil,
                        showStructuredOptions: !displayedBlocks.isEmpty
                    )
                    .environment(\.athlthAudioCoachSaveAndClose) {
                        // This personal exercise has its own configuration;
                        // saving must not replace the global coach template.
                        personalOptions.audioCoachConfiguration =
                            audioCoachDraft.templateConfiguration()
                        showingPersonalAudioCoach = false
                    }
                    .padding(16)
                }
                .navigationTitle("Audio Coach")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancel", "Avbryt")) {
                            showingPersonalAudioCoach = false
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingPersonalSpotify) {
            ATHLTHWorkoutSpotifyOptionsSheet(
                playlist: $personalOptions.spotifyPlaylist,
                autoplay: $personalOptions.spotifyAutoplayOnStart,
                intervalTrack: $personalOptions.spotifyIntervalTrack,
                supportsIntervals: displayedBlocks.contains {
                    $0.kind == .run && $0.cardioActivity != .walking
                },
                workoutSteps: Binding(get: {
                    personalOptions.applyingStepSongs(to: displayedBlocks)
                }, set: { updated in
                    let original = displayedBlocks
                    guard updated.count == original.count else { return }
                    for index in updated.indices where updated[index].editorDragID == original[index].editorDragID {
                        let song = updated[index].spotifyTrack
                        personalOptions.stepSongs[index] = song == original[index].spotifyTrack ? nil : song
                        if song == nil && original[index].spotifyTrack != nil {
                            personalOptions.clearedStepSongIndices.insert(index)
                        } else {
                            personalOptions.clearedStepSongIndices.remove(index)
                        }
                        let restSong = updated[index].spotifySetRestTrack
                        personalOptions.setRestSongs[index] = restSong == original[index].spotifySetRestTrack ? nil : restSong
                        if restSong == nil && original[index].spotifySetRestTrack != nil {
                            personalOptions.clearedSetRestSongIndices.insert(index)
                        } else {
                            personalOptions.clearedSetRestSongIndices.remove(index)
                        }
                    }
                })
            )
        }
        .sheet(
            isPresented: $askingForPersonalTargets,
            onDismiss: finishDetailGoalSelection
        ) {
            ATHLTHWorkoutQuickTargetSheet(
                workoutName: entry.title,
                isRunning: entry.plannedSession().kind == .running,
                durationMinutes: entry.estimatedDurationMinutes,
                partCount: entry.blocks.count,
                workoutSteps: displayedBlocks,
                savingToLibrary: false
            ) { decision in
                detailQuickGoalDecision = decision
                askingForPersonalTargets = false
            }
        }
        .sheet(isPresented: $editingPersonalTargets) {
            NavigationStack {
                ScrollView {
                    ATHLTHWorkoutRecipePreview(
                        title: entry.title,
                        summary: entry.summary,
                        category: entry.category,
                        symbol: entry.systemImage,
                        difficulty: entry.difficulty,
                        durationMinutes: entry.estimatedDurationMinutes,
                        blocks: personalBlocks ?? displayedBlocks,
                        compactDetailLayout: true,
                        detailAdvancedMode: .constant(true),
                        onUpdateBlock: { index, updated in
                            guard var draft = personalBlocks,
                                  draft.indices.contains(index) else { return }
                            draft[index] = updated
                            personalBlocks = draft
                        }
                    )
                    .padding(18)
                }
                .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                .navigationTitle(tr("Personal targets", "Personlige øktmål"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancel", "Avbryt")) {
                            editingPersonalTargets = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Save targets", "Lagre mål")) {
                            guard let personalBlocks else { return }
                            saveTargets(personalBlocks)
                        }
                    }
                }
            }
        }
        .sheet(item: $preparedShare) { draft in
            ATHLTHShareSheet(draft: draft)
        }
        .confirmationDialog(
            tr("Reset your personal targets?", "Nullstille dine personlige mål?"),
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button(tr("Reset", "Nullstill"), role: .destructive) {
                resetPersonalTargets()
            }
        } message: {
            Text(tr(
                "Your saved pace, song choices, Spotify and Audio Coach options will be removed. The library workout stays unchanged.",
                "Lagret fart, sangvalg, Spotify og Audio Coach fjernes. Bibliotekøkten forblir uendret."
            ))
        }
        .alert(tr("Could not complete action", "Kunne ikke fullføre"),
               isPresented: Binding(
                   get: { shareError != nil },
                   set: { if !$0 { shareError = nil } }
               )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareError ?? "")
        }
        .fullScreenCover(isPresented: $showingWorkout) {
            if let selectedWorkout = pendingLaunchWorkout {
                StructuredWorkoutSessionView(workout: selectedWorkout)
                    .environmentObject(session)
            }
        }
        .onAppear {
            reloadPersonalTargets()
            reloadPersonalOptions()
            originalCompletions = StructuredWorkoutCompletionStore.load(
                userID: session.profile.userID
            )
        }
        .onChange(of: session.profile.userID) { _, _ in
            reloadPersonalTargets()
            reloadPersonalOptions()
        }
        .onChange(of: personalOptions) { _, updated in
            ATHLTHWorkoutPersonalOptionsStore.save(
                updated, userID: accountKey, workoutID: entry.id
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { _ in
            originalCompletions = StructuredWorkoutCompletionStore.load(
                userID: session.profile.userID
            )
        }
        .sheet(isPresented: $showingEditor) {
            WorkoutTemplateBuilderView(
                initialTitle: entry.title,
                initialBlocks: personalOptions.applyingStepSongs(to: displayedBlocks),
                draftContext: "catalog-copy-\(entry.slug)",
                sourceTemplateID: entry.id
            )
        }
    }
}

extension WorkoutTemplateCatalogEntry {
    static let fallbackCatalog:
        [WorkoutTemplateCatalogEntry] = [
            WorkoutTemplateCatalogEntry(
                id: UUID(
                    uuidString:
                        "C3000000-0000-0000-0000-000000000001"
                )!,
                slug: "hyrox-full-race-simulation",
                title: "Hybrid Race Simulation",
                summary:
                    ATHLTHLocalization.choose(english: "Full race-order simulation with eight 1 km runs and all eight stations.", norwegian: "Full simulering i konkurranserekkefølge med åtte løp på 1 km og alle åtte stasjonene."),
                category: "hybrid",
                difficulty: "Advanced",
                estimatedDurationMinutes: 90,
                tags: [
                    "hyrox",
                    "hybrid",
                    "race-simulation"
                ],
                sourceLabel: "ATHLTH",
                sourceURL: nil,
                blocks: hyroxFullBlocks,
                sortOrder: 10
            ),
            WorkoutTemplateCatalogEntry(
                id: UUID(
                    uuidString:
                        "C3000000-0000-0000-0000-000000000002"
                )!,
                slug: "hyrox-half-simulation",
                title: "Hybrid Race Half Simulation",
                summary:
                    ATHLTHLocalization.choose(english: "Shorter race-order session with 500 m runs and reduced station volume.", norwegian: "Kortere økt i konkurranserekkefølge med løp på 500 m og mindre mengde på stasjonene."),
                category: "hybrid",
                difficulty: "Intermediate",
                estimatedDurationMinutes: 50,
                tags: [
                    "hyrox",
                    "hybrid",
                    "simulation"
                ],
                sourceLabel: "ATHLTH",
                sourceURL: nil,
                blocks: hyroxHalfBlocks,
                sortOrder: 20
            ),
            WorkoutTemplateCatalogEntry(
                id: UUID(
                    uuidString:
                        "C3000000-0000-0000-0000-000000000003"
                )!,
                slug: "hyrox-pft",
                title: "Hybrid Fitness Test",
                summary:
                    ATHLTHLocalization.choose(english: "A timed test of running and functional stations.", norwegian: "En test på tid med løp og funksjonelle stasjoner."),
                category: "hybrid",
                difficulty: ATHLTHLocalization.choose(english: "All levels", norwegian: "Alle nivåer"),
                estimatedDurationMinutes: 35,
                tags: ["hyrox", "pft", "fitness-test"],
                sourceLabel: "ATHLTH",
                sourceURL: nil,
                blocks: hyroxPFTBlocks,
                sortOrder: 30
            )
        ]

    private static let hyroxFullBlocks:
        [WorkoutTemplateBlock] = {
            let stations:
                [(String, String, Double?, Int?)] = [
                    ("SkiErg", "ski-erg", 1_000, nil),
                    ("Sled Push", "sled-push", 50, nil),
                    ("Sled Pull", "sled-pull", 50, nil),
                    (
                        "Burpee Broad Jumps",
                        "burpee-broad-jump",
                        80,
                        nil
                    ),
                    ("Rowing Machine", "rowing-erg", 1_000, nil),
                    (
                        "Farmers Carry",
                        "farmers-carry",
                        200,
                        nil
                    ),
                    (
                        "Sandbag Lunges",
                        "sandbag-walking-lunge",
                        100,
                        nil
                    ),
                    ("Wall Balls", "wall-ball", nil, 100)
                ]

            var result: [WorkoutTemplateBlock] = []

            for (index, station) in
                stations.enumerated() {
                result.append(
                    WorkoutTemplateBlock(
                        sequence: index * 2 + 1,
                        kind: .run,
                        title: "Run \(index + 1)",
                        exerciseSlug: nil,
                        distanceMeters: 1_000,
                        repetitions: nil,
                        durationSeconds: nil,
                        targetWeightKilograms: nil,
                        loadNote: nil,
                        notes: nil
                    )
                )

                result.append(
                    WorkoutTemplateBlock(
                        sequence: index * 2 + 2,
                        kind: .exercise,
                        title: station.0,
                        exerciseSlug: station.1,
                        distanceMeters: station.2,
                        repetitions: station.3,
                        durationSeconds: nil,
                        targetWeightKilograms: nil,
                        loadNote:
                            [
                                "sled-push",
                                "sled-pull",
                                "farmers-carry",
                                "sandbag-walking-lunge",
                                "wall-ball"
                            ].contains(station.1)
                                ? "Use your division race load"
                                : nil,
                        notes: nil
                    )
                )
            }

            return result
        }()

    private static let hyroxHalfBlocks:
        [WorkoutTemplateBlock] =
            hyroxFullBlocks.map { block in
                WorkoutTemplateBlock(
                    sequence: block.sequence,
                    kind: block.kind,
                    title: block.title,
                    exerciseSlug: block.exerciseSlug,
                    distanceMeters:
                        block.distanceMeters.map {
                            $0 / 2
                        },
                    repetitions:
                        block.repetitions.map {
                            max($0 / 2, 1)
                        },
                    durationSeconds:
                        block.durationSeconds,
                    targetWeightKilograms:
                        block.targetWeightKilograms,
                    loadNote:
                        block.loadNote == nil
                            ? nil
                            : ATHLTHLocalization.choose(english: "Use a controlled training load", norwegian: "Bruk en kontrollert treningsvekt"),
                    notes: block.notes
                )
            }

    private static let hyroxPFTBlocks:
        [WorkoutTemplateBlock] = [
            WorkoutTemplateBlock(
                sequence: 1,
                kind: .run,
                title: "Run",
                exerciseSlug: nil,
                distanceMeters: 1_000,
                repetitions: nil,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes: nil
            ),
            WorkoutTemplateBlock(
                sequence: 2,
                kind: .exercise,
                title: "Burpee Broad Jumps",
                exerciseSlug: "burpee-broad-jump",
                distanceMeters: nil,
                repetitions: 50,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes: nil
            ),
            WorkoutTemplateBlock(
                sequence: 3,
                kind: .exercise,
                title: "Stationary Lunges",
                exerciseSlug: "stationary-lunge",
                distanceMeters: nil,
                repetitions: 100,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes: nil
            ),
            WorkoutTemplateBlock(
                sequence: 4,
                kind: .exercise,
                title: ATHLTHLocalization.choose(english: "Rowing Machine / Run", norwegian: "Romaskin / løp"),
                exerciseSlug: "rowing-erg",
                distanceMeters: 1_000,
                repetitions: nil,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes:
                    ATHLTHLocalization.choose(english: "Use the rower, or run if the rower option is unavailable.", norwegian: "Bruk romaskinen, eller løp hvis den ikke er ledig.")
            ),
            WorkoutTemplateBlock(
                sequence: 5,
                kind: .exercise,
                title: "Hand-Release Push-Ups",
                exerciseSlug: "hand-release-push-up",
                distanceMeters: nil,
                repetitions: 30,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes: nil
            ),
            WorkoutTemplateBlock(
                sequence: 6,
                kind: .exercise,
                title: "Wall Balls",
                exerciseSlug: "wall-ball",
                distanceMeters: nil,
                repetitions: 100,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote:
                    "6 kg / 4 kg as specified for the hybrid fitness test",
                notes: nil
            )
        ]
}


struct MyWorkoutTemplatesView: View {
    var onStartRunning: ((RunningWorkoutTemplate) -> Void)? = nil
    var showsFavoritesFilter = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore

    @State private var completionHistory:
        [StructuredWorkoutCompletion] = []
    @State private var runningCompletionHistory:
        [ATHLTHCompletedRunningPerformance] = []

    private func refreshHistory() {
        completionHistory = StructuredWorkoutCompletionStore.load(
            userID: session.profile.userID
        )
        runningCompletionHistory = ATHLTHRunningPerformanceHistory.load(
            userID: session.profile.userID
        )
    }

    @State private var showingRunningBuilder = false
    @State private var showingHybridBuilder = false
    @State private var displayMode: ATHLTHLibraryDisplayMode = .list
    @State private var preferredColumns = 0
    @State private var libraryViewWidth: CGFloat = 390
    @State private var query = ""
    @State private var searchExpanded = false
    @State private var favoritesOnly = false
    @State private var visibleLimit = ATHLTHLibraryPagination.pageSize

    private var displayedRunningWorkouts: [RunningWorkoutTemplate] {
        runningLibrary.customTemplates.filter {
            (query.isEmpty || $0.title.localizedStandardContains(query)) &&
            (!showsFavoritesFilter || !favoritesOnly || favorites.isFavorite(.workout, itemID: $0.id.uuidString))
        }
    }

    private var displayedSavedWorkouts: [PlannedSession] {
        session.personalWorkoutTemplates.filter {
            (query.isEmpty || $0.title.localizedStandardContains(query)) &&
            (!showsFavoritesFilter || !favoritesOnly || favorites.isFavorite(.workout, itemID: $0.id.uuidString))
        }
    }

    private var pagedRunningWorkouts: [RunningWorkoutTemplate] {
        ATHLTHLibraryPagination.visible(displayedRunningWorkouts, limit: visibleLimit)
    }

    private var pagedSavedWorkouts: [PlannedSession] {
        ATHLTHLibraryPagination.visible(
            displayedSavedWorkouts,
            limit: max(0, visibleLimit - pagedRunningWorkouts.count)
        )
    }

    private var libraryColumns: [GridItem] {
        ATHLTHLibraryResponsiveLayout.columns(
            mode: displayMode,
            width: libraryViewWidth,
            reservedHorizontalSpace: 36,
            accessibilityText: dynamicTypeSize.isAccessibilitySize,
            preferredColumns: preferredColumns
        )
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "View", norwegian: "Visning"
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Spacer()
                    Button { searchExpanded.toggle() } label: {
                        Image(systemName: "magnifyingglass").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Search workouts", norwegian: "Søk i økter"))
                    ATHLTHLibraryDisplayPicker(
                        selection: $displayMode,
                        columns: $preferredColumns
                    )
                }
                if showsFavoritesFilter {
                HStack(spacing: 10) {
                    Button { favoritesOnly.toggle() } label: {
                        Label(ATHLTHLocalization.choose(english: "Favorites", norwegian: "Favoritter"),
                              systemImage: favoritesOnly ? "star.fill" : "star")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(favoritesOnly ? [.isSelected] : [])
                    Spacer()
                }
                }
                if searchExpanded || !query.isEmpty {
                    TextField(ATHLTHLocalization.choose(
                        english: "Search my workouts", norwegian: "Søk i mine treningsøkter"),
                        text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(ATHLTHPlanDesign.surface,
                            in: RoundedRectangle(cornerRadius: 15))
                }
                HStack(spacing: 10) {
                    Button {
                        showingRunningBuilder = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Running workout", norwegian: "Løpeøkt"
                        ), systemImage: "figure.run")
                            .frame(maxWidth: .infinity)
                    }
                    Button {
                        showingHybridBuilder = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Strength / hybrid", norwegian: "Styrke / hybrid"
                        ), systemImage: "dumbbell")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                if !pagedRunningWorkouts.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "SAVED DETAILED RUNS", norwegian: "LAGREDE DETALJØKTER"
                    ))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    LazyVGrid(columns: libraryColumns, spacing: 10) {
                    ForEach(pagedRunningWorkouts) { workout in
                        VStack(alignment: .trailing, spacing: 5) {
                        NavigationLink {
                            RunningWorkoutDetailView(
                                workout: workout,
                                selectionTitle: nil,
                                onSelect: nil,
                                onStart: onStartRunning
                            )
                        } label: {
                            HStack {
                                Label(workout.title, systemImage: "figure.run")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                VStack(alignment: .trailing, spacing: 5) {
                                    Text("\(workout.blocks.count) " +
                                         ATHLTHLocalization.choose(
                                             english: "phases", norwegian: "deler"
                                         ))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let last = ATHLTHLibraryWorkoutHistory.running(
                                        id: workout.id, records: runningCompletionHistory
                                    ) {
                                        ATHLTHLastWorkoutHistoryLabel(summary: last)
                                    }
                                }
                                Image(systemName: "chevron.right")
                            }
                            .padding(14)
                            .frame(minHeight: ATHLTHPlanDesign.minTapHeight)
                            .athlthPlanCard(radius: 18)
                        }
                        .buttonStyle(.plain)
                        LibraryFavoriteButton(kind: .workout,
                            itemID: workout.id.uuidString, title: workout.title,
                            subtitle: "", icon: "figure.run")
                        }
                    }
                    }
                }

                if !completionHistory.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(ATHLTHLocalization.choose(
                            english: "RECENTLY COMPLETED",
                            norwegian: "NYLIG GJENNOMFØRT"
                        ))
                            .font(.caption2.weight(.bold))
                            .tracking(1.7)
                            .foregroundStyle(
                                ATHLTHTheme.mutedText
                            )

                        ForEach(
                            completionHistory.prefix(3)
                        ) { completion in
                            HStack(spacing: 12) {
                                Image(
                                    systemName:
                                        "checkmark.circle.fill"
                                )
                                .foregroundStyle(.green)
                                .frame(width: 34, height: 34)
                                .background(
                                    Color.green.opacity(0.09),
                                    in: Circle()
                                )

                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    Text(completion.title)
                                        .font(
                                            .subheadline
                                                .weight(.semibold)
                                        )

                                    Text(
                                        "\(completion.completedBlockCount)/\(completion.totalBlockCount) " +
                                    ATHLTHLocalization.choose(english: "blocks", norwegian: "blokker") +
                                    " · \(completion.endedAt.formatted(date: .abbreviated, time: .shortened))"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()
                            }
                            .padding(12)
                            .athlthPlanCard(radius: 17)
                        }
                    }
                }

                if displayedSavedWorkouts.isEmpty &&
                   displayedRunningWorkouts.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(
                            english: "No saved workouts", norwegian: "Ingen lagrede treningsøkter"
                        ),
                        systemImage: "rectangle.stack",
                        description: Text(
                            ATHLTHLocalization.choose(
                            english: "Save a workout from the Library or create one of your own.",
                            norwegian: "Lagre en økt fra biblioteket, eller lag din egen."
                        )
                        )
                    )
                    .padding(.top, 60)
                } else {
                    LazyVGrid(columns: libraryColumns, spacing: 10) {
                        ForEach(pagedSavedWorkouts) { workout in
                            savedWorkoutCard(workout)
                        }
                    }
                }
                ATHLTHLibraryLoadMoreButton(
                    shown: pagedRunningWorkouts.count + pagedSavedWorkouts.count,
                    total: displayedRunningWorkouts.count + displayedSavedWorkouts.count
                ) {
                    visibleLimit += ATHLTHLibraryPagination.pageSize
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: query) { _, _ in
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onChange(of: favoritesOnly) { _, _ in
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < -28
        } action: { _, isPulling in
            if isPulling { searchExpanded = true }
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "My workouts", norwegian: "Mine treningsøkter"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingRunningBuilder) {
            WorkoutTemplateBuilderView(draftContext: "my-library-running-workout", initialActivity: .running)
        }
        .sheet(isPresented: $showingHybridBuilder) {
            WorkoutTemplateBuilderView()
        }
        .onAppear {
            refreshHistory()
            displayMode = .load(userID: session.profile.userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: session.profile.userID)
            Task { await favorites.refresh() }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            libraryViewWidth = width
        }
        .onChange(of: session.profile.userID) { _, id in
            displayMode = .load(userID: id)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: id)
        }
        .onChange(of: displayMode) { _, mode in
            mode.save(userID: session.profile.userID)
        }
        .onChange(of: preferredColumns) { _, value in
            ATHLTHLibraryColumnPreference.save(value, userID: session.profile.userID)
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { _ in
            refreshHistory()
        }
    }

    private func compactPersonalWorkoutCard(
        _ workout: PlannedSession
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ATHLTHWorkoutLibraryArtwork(
                scene: ATHLTHPlanWorkoutArtwork.libraryScene(category: workout.workoutCategory ?? workout.kind.rawValue, title: workout.title, blocks: workout.resolvedWorkoutBlocks),
                symbol: workout.kind.systemImage, grid: true
            )
            Text(workout.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(savedWorkoutSubtitle(workout))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
            HStack(spacing: 5) {
                LibraryFavoriteButton(
                    kind: .workout,
                    itemID: workout.id.uuidString,
                    title: workout.title,
                    subtitle: "",
                    icon: "dumbbell"
                )
                Spacer(minLength: 3)
                Menu {
                    Button(role: .destructive) {
                        session.deleteSavedWorkoutTemplate(workout.id)
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Delete", norwegian: "Slett"
                            ),
                            systemImage: "trash"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 34, height: 34)
                        .background(
                            ATHLTHPlanDesign.selectedSurface, in: Circle()
                        )
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 17))
        .overlay {
            RoundedRectangle(cornerRadius: 17)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.7), lineWidth: 0.8)
        }
    }

    private func savedWorkoutCard(
        _ workout: PlannedSession
    ) -> some View {
        Group {
            if displayMode == .grid {
                compactPersonalWorkoutCard(workout)
            } else {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ATHLTHWorkoutLibraryArtwork(
                    scene: ATHLTHPlanWorkoutArtwork.libraryScene(category: workout.workoutCategory ?? workout.kind.rawValue, title: workout.title, blocks: workout.resolvedWorkoutBlocks),
                    symbol: workout.kind.systemImage, grid: false
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.title)
                        .font(.headline)
                        .lineLimit(displayMode == .grid ? 2 : 3)

                    Text(savedWorkoutSubtitle(workout))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let last = ATHLTHLibraryWorkoutHistory.savedWorkout(
                        id: workout.id, completions: completionHistory
                    ) {
                        ATHLTHLastWorkoutHistoryLabel(summary: last)
                            .padding(.top, 4)
                    }
                }

                Spacer()
                LibraryFavoriteButton(kind: .workout,
                    itemID: workout.id.uuidString, title: workout.title,
                    subtitle: "", icon: "dumbbell")

                Menu {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Delete", norwegian: "Slett"
                        ),
                        role: .destructive
                    ) {
                        session.deleteSavedWorkoutTemplate(
                            workout.id
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }

            if workout.isStructuredWorkout && displayMode == .list {
                HStack(spacing: 7) {
                    ForEach(
                        workout.resolvedWorkoutBlocks
                            .prefix(4)
                    ) { block in
                        Label(
                            block.title,
                            systemImage:
                                block.kind.systemImage
                        )
                        .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.8)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(
                            Color.primary.opacity(0.045),
                            in: Capsule()
                        )
                    }

                    Spacer(minLength: 0)
                }
            }
        }
        .athlthExerciseLibraryRowChrome(isWorkoutPicker: false)
            }
        }
    }

    private func savedWorkoutSubtitle(
        _ workout: PlannedSession
    ) -> String {
        if workout.isStructuredWorkout {
            let category = workout.workoutCategory?.capitalized ??
                ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt")
            return category + " · \(workout.resolvedWorkoutBlocks.count) " +
                ATHLTHLocalization.choose(english: "blocks", norwegian: "blokker")
        }

        return workout.kind.title
    }
}

/// SwiftUI's native drag preview follows the finger while dropEntered moves
/// nearby cards in real time. No new workout model or plan save is triggered
/// until the athlete finishes interacting with the editor.
private struct ATHLTHWorkoutTimelineDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var activeID: UUID?
    @Binding var hoveredID: UUID?
    let reorder: (UUID, UUID) -> Void

    func dropEntered(info: DropInfo) {
        guard let activeID, activeID != targetID else { return }
        hoveredID = targetID
        reorder(activeID, targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if hoveredID == targetID { hoveredID = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard activeID != nil else { return false }
        activeID = nil
        hoveredID = nil
        return true
    }
}

struct ATHLTHPlanCopyDay: Identifiable, Hashable {
    let weekIndex: Int
    let weekday: Int
    let date: Date
    let hasWorkout: Bool
    let isSource: Bool

    var id: Int { weekIndex * 7 + weekday }
}

/// Account-scoped scratch invitation settings. Keep the ID stable on retry.
struct ATHLTHInlineWorkoutFriendPlan: Codable, Hashable {
    var id = UUID()
    var isVisible = false
    var friendIDs: Set<UUID> = []
    var physicalMeetup = true
    var meetingPoint: PlannedWorkoutMeetingPoint? = nil

    static let maximumFriends = 5
    var hasFriends: Bool { !friendIDs.isEmpty }
    var requiresGroupLobby: Bool { friendIDs.count > 1 }
    var partnerID: UUID? {
        friendIDs.count == 1 ? friendIDs.first : nil
    }
    static func preselected(_ partnerID: UUID?, physical: Bool,
                            meetingPoint: PlannedWorkoutMeetingPoint?) -> Self {
        .init(isVisible: partnerID != nil,
              friendIDs: Set([partnerID].compactMap { $0 }),
              physicalMeetup: physical, meetingPoint: physical ? meetingPoint : nil)
    }
}

private enum ATHLTHWorkoutExtraDestination: String, Identifiable {
    case gear
    case friendMeetingPoint
    case spotify
    case basicExercise
    case audioCoach
    case motion
    case ghostRace
    case navigation
    case trainingPlace

    var id: String { rawValue }
}

/// The sheet's selection is the authoritative presentation state.
/// A restored workout draft may regenerate each block's ephemeral drag ID,
/// so retain the initial recipe position/content as a safe fallback.
struct ATHLTHWorkoutStudioStepEditorSelection: Identifiable {
    let id: UUID
    private let originalIndex: Int
    private let originalBlock: WorkoutTemplateBlock

    init?(blockID: UUID, blocks: [WorkoutTemplateBlock]) {
        guard let index = blocks.firstIndex(where: {
            $0.editorDragID == blockID
        }) else { return nil }
        id = blockID
        originalIndex = index
        originalBlock = blocks[index]
    }

    func index(in blocks: [WorkoutTemplateBlock]) -> Int? {
        if let index = blocks.firstIndex(where: { $0.editorDragID == id }) {
            return index
        }
        // Restoring a persisted draft regenerates editorDragID. Match the
        // same recipe before considering a row with the same sequence/kind.
        if blocks.indices.contains(originalIndex),
           blocks[originalIndex] == originalBlock {
            return originalIndex
        }
        if let index = blocks.firstIndex(of: originalBlock) {
            return index
        }
        if blocks.indices.contains(originalIndex),
           blocks[originalIndex].sequence == originalBlock.sequence,
           blocks[originalIndex].kind == originalBlock.kind {
            return originalIndex
        }
        return nil
    }
}

/// Native iPad page sheets default to a paper-sized width. Large exercise
/// libraries need the *available page*, otherwise the user still sees the
/// narrow centered popup despite requesting the large height detent.
private struct ATHLTHWideLibraryPickerSizing: PresentationSizing {
    let width: CGFloat

    func proposedSize(
        for root: PresentationSizingRoot,
        context: PresentationSizingContext
    ) -> ProposedViewSize {
        ProposedViewSize(width: width, height: nil)
    }
}

/// The destination determines persistence and sharing, never the editor.
enum ATHLTHWorkoutEditorDestination: Equatable {
    case library, standalone, plan, quickStart, sharedDraft, sharedRevision

    static func resolve(quickStart: Bool, sharedRevision: Bool,
                        sharedDraft: Bool, plan: Bool, standalone: Bool) -> Self {
        if quickStart { return .quickStart }
        if sharedRevision { return .sharedRevision }
        if sharedDraft { return .sharedDraft }
        if plan { return .plan }
        if standalone { return .standalone }
        return .library
    }

    var isShared: Bool { self == .sharedDraft || self == .sharedRevision }
    var requiresCalendarEstimate: Bool { self != .library }
    var canSaveLibraryCopy: Bool { self != .library && self != .sharedRevision }
}

/// The editor's visibility must not select the workout execution mode.
@MainActor
enum ATHLTHWorkoutOverviewPresentationPolicy {
    static func startsInBuilder(explicitRequest: Bool, restoredBuilderOpen: Bool? = nil) -> Bool {
        restoredBuilderOpen ?? explicitRequest
    }

    static func requiresDetailedExecution(_ blocks: [WorkoutTemplateBlock]) -> Bool {
        let efforts = blocks.filter { !$0.isRestOrActiveRecovery }
        return efforts.count > 1 || blocks.contains {
            $0.groupID != nil || $0.isRestOrActiveRecovery ||
            $0.resolvedPhase == .warmup || $0.resolvedPhase == .cooldown
        }
    }
}

struct WorkoutTemplateBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var settings: AppSettingsStore

    @State private var title = ""
    @State private var blocks: [WorkoutTemplateBlock] = []
    @State private var selectedRouteID: UUID?
    @State private var showingExercisePicker = false
    @State private var showingRunningExercisePicker = false
    @State private var cardioPickerWalking: Bool? = nil
    @State private var combinedCardioPicker = false
    @State private var resumeExercisePickerAfterWake = false
    /// How many were added since the exercise list was opened.
    @State private var exercisesAddedInPicker = 0
    @State private var resumeRunningPickerAfterWake = false
    @State private var resumeAuxiliarySheetAfterWake: String?
    @State private var quickStepDraft: WorkoutTemplateBlock?
    @State private var workbenchCoachImproving = false
    @State private var workbenchCoachOriginal: [WorkoutTemplateBlock] = []
    @State private var workbenchCoachSupplementPhase: WorkoutPhaseKind = .main
    @State private var workbenchCoachReplacement: ATHLTHCoachChatWorkoutDraft?
    @State private var selectedExerciseInfo: WorkoutTemplateBlock?
    @State private var overviewExerciseTargetIDs: Set<UUID> = []
    @State private var selectedExerciseReplacement: WorkoutTemplateBlock?
    @State private var selectedPhase: WorkoutPhaseKind = .main
    @State private var expandedBlockIndex: Int?
    @State private var overviewLiveDrag = ATHLTHLiveCardDrag()
    @State private var reorderInProgress = false
    @State private var draggingSectionID: UUID?
    @State private var hoveredSectionID: UUID?
    @State private var draggingGroupMemberID: UUID?
    @State private var hoveredGroupMemberID: UUID?
    @State private var exerciseTargetGroupID: UUID?
    @State private var pendingNewGroupKind: WorkoutBlockGroupKind?
    @ScaledMetric(relativeTo: .subheadline) private var circuitStationRowHeight: CGFloat = 48
    @State private var formatPickerRounds = 3
    @State private var formatPickerClock: TimeInterval = 60
    @State private var confirmingFormatExerciseChange = false
    @State private var collapsedGroupIDs: Set<UUID> = []
    @State private var showingDiscardConfirmation = false
    // Wait for the confirmation sheet to close before dismissing its editor.
    // Dismissing both presentations in one update can strand the old host.
    @State private var closeAfterDraftDecision = false
    @State private var manualDurationMinutes: Int?
    @State private var durationMemo = ATHLTHProjectionMemo<DurationProjectionKey, Int?>()
    @State private var overviewMemo = ATHLTHProjectionMemo<ATHLTHBasicFormatProjection.CacheKey, [ATHLTHBasicFormatProjection.Item]>()
    @State private var overviewRowMemo = ATHLTHBoundedProjectionMemo<OverviewRowKey, OverviewRowMetrics>(capacity: 64)
    @State private var overviewIntervalMemo = ATHLTHBoundedProjectionMemo<
        ATHLTHStudioPhaseRenderRows.ProjectionKey, ATHLTHStudioPhaseRenderRows.GroupIndex
    >(capacity: 16)

    private struct OverviewRowKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let walking: Bool
    }

    private struct OverviewRowMetrics {
        let isFourByFour: Bool
        let effortZones: ClosedRange<Int>?
        let seconds: TimeInterval?
    }

    private func overviewRowMetrics(_ portion: [WorkoutTemplateBlock]) -> OverviewRowMetrics {
        let key = OverviewRowKey(blocks: portion, walking: initialActivity == .walking)
        return overviewRowMemo.value(for: key) {
            OverviewRowMetrics(
                isFourByFour: ATHLTHCompoundExerciseCatalog.fourByFourRecovery(portion) != nil,
                effortZones: ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(
                    for: portion.filter { !$0.isRestOrActiveRecovery }),
                seconds: ATHLTHWorkoutDurationEstimator.previewSeconds(
                    for: portion, defaultActivity: key.walking ? .walking : .running)
            )
        }
    }
    @State private var durationInputText = ""
    @State private var allRoundsExpandedIDs: Set<UUID> = []
    @State private var draftRestored = false
    @State private var draftActive = false
    @State private var initialQuickAddConsumed = false
    @State private var studioActuallyBackgrounded = false
    @State private var draftFinished = false
    @State private var draftNotice = false
    @State private var pendingDraftCheckpoint: Task<Void, Never>?
    @State private var showingBlockPicker = false
    @State private var showingPickerTrainingForms = false
    @State private var blockPickerPage: ATHLTHBlockPickerPage = .all
    @State private var addingOtherRunningContent = false
    @State private var savedWorkoutActivityScope: ATHLTHWorkoutLibraryActivityScope = .all
    @State private var showingSavedWorkoutPicker = false
    @State private var showingStudioRoutePicker = false
    @State private var showingStudioRouteBuilder = false
    @State private var studioStepEditorSelection: ATHLTHWorkoutStudioStepEditorSelection?
    @State private var inlineStudioStepID: UUID?
    @State private var inlineStudioIntervalID: UUID?
    private struct BasicFormatSelection: Identifiable {
        let id: UUID
        var scopedRecovery: Bool? = nil
    }
    @State private var basicFormatSelection: BasicFormatSelection?
    @State private var expandedBasicFormats: Set<UUID> = []
    @State private var basicFormatStepAfterDismiss: UUID?
    @State private var studioEditorWidth: CGFloat = 0
    @State private var workbenchHistory = ATHLTHWorkoutWorkbenchHistory()
    @State private var showingWorkbenchCoach = false
    @State private var workbenchCoachIntake = ATHLTHCoachChatWorkoutIntake()
    @State private var workbenchCoachPlaceTouched = false
    /// The share of running the athlete asked for, kept when the length changes.
    @State private var workbenchCoachRunShare = 50
    @ScaledMetric(relativeTo: .subheadline) private var workbenchCoachDurationTileWidth: CGFloat = 118
    @State private var workbenchCoachDrafts: [ATHLTHCoachChatWorkoutDraft] = []
    @State private var workbenchCoachRecoveryRequest: UUID?
    @State private var workbenchCoachNotice: String?
    @State private var workbenchCoachMenu: WorkbenchCoachMenu?
    @State private var workbenchCoachOwner: UUID?
    @Environment(\.dynamicTypeSize) private var studioDynamicType
    @SceneStorage("athlth.workoutStudio.summaryWidth") private var studioSummaryFraction = 0.29
    @SceneStorage("athlth.workoutStudio.inspectorWidth") private var studioInspectorFraction = 0.34
    @State private var showingStudioStepSongPicker = false
    @State private var selectedWorkoutExtra: ATHLTHWorkoutExtraDestination?
    @State private var showsTrainingPlace = false
    @State private var overviewTrainingPlace: PlannedWorkoutMeetingPoint?
    @State private var trainingPlaceNotice: String?
    @State private var buildingTripWarmup = false
    @State private var choosingTripOrigin = false
    @State private var showingTripOriginPicker = false
    @State private var tripOriginLatitude: Double?
    @State private var tripOriginLongitude: Double?
    @State private var motionIncluded: Bool?
    @State private var tripWarmupRouteID: UUID?
    @State private var inlineFriendPlan = ATHLTHInlineWorkoutFriendPlan()
    @AppStorage("athlth.watch.preferredQuickRunCompetition")
    private var quickRunWatchCompetitionStart = false
    @State private var selectedBasicTargetBlockIDs: Set<UUID>?
    @State private var selectedBasicExerciseTitle = ""
    @State private var audioCoachDraft: AudioCoachDraft
    @State private var routeGuardianDraft: RouteGuardianDraft
    @State private var ghostDraft: GhostQuickStartDraft
    @State private var intervalGhostConfiguration = ATHLTHIntervalGhostPacer.WorkoutConfiguration()
    @State private var coachIsCustomized: Bool
    @State private var routeIsCustomized: Bool
    @State private var guidanceDefaultsLoaded = false
    @State private var selectedWorkoutGearIDs: Set<UUID> = []
    @State private var gearSelectionTouched = false
    @State private var selectedSpotifyPlaylist: SpotifyPlaylistReference?
    @State private var spotifyAutoplayOnStart: Bool?
    @State private var spotifyIntervalTrack: ATHLTHSpotifyIntervalTrack?
    @State private var studioRoutePhase: WorkoutPhaseKind = .main
    @State private var studioVisiblePhases: Set<WorkoutPhaseKind> = []
    // Presentation state only: overview and builder share the same recipe.
    @State private var studioAdvanced = false
    @State private var studioBasicRunMode: RunQuickStartMode = .free
    @State private var studioBasicGoalSelected = false
    @State private var studioBasicGhostSelected = false
    @State private var studioBasicGoalKind: ATHLTHBasicRunGoalKind = .distance
    @State private var studioBasicGoalDistance = 5
    @State private var studioBasicGoalMinutes = 30
    @State private var studioBasicGoalPace = 360
    @State private var studioBasicGoalZone = 2
    @State private var studioBasicGhostMinutes = 40
    @State private var studioBasicRunEnvironment: RunEnvironment = .outdoor
    /// An environment the athlete chose is never replaced by a default, an
    /// added treadmill, Coach or a later change of the whole workout.
    @State private var environmentChosenManually = false
    @State private var manualEnvironmentStepIDs: Set<UUID> = []
    @State private var studioBasicDate = Date()
    @State private var pendingBasicLibraryWorkout: PlannedSession?
    @State private var confirmingBasicLibraryReplacement = false
    @State private var studioBasicOwnedBlockIDs: Set<UUID> = []
    @State private var basicContentsExpanded = true
    @State private var studioBasicWorkoutTitle: String?
    @State private var showingCopyPicker = false
    @State private var showingWorkoutReview = false
    @State private var pendingExerciseChoice: WorkoutBlockGroupKind?
    @State private var pendingFormatChoice: WorkoutBlockGroupKind?
    @State private var newIntervalFormat: ATHLTHPendingIntervalFormatDraft?
    // Keep checkpoint updates separate from the presentation identity.
    @State private var pendingIntervalFormat: ATHLTHPendingIntervalFormatDraft?
    @State private var configuringStrengthFormat = false
    @State private var pendingSavedWorkoutPicker = false
    @State private var pendingStandaloneExercise = false
    @State private var pendingCopyDayIDs: Set<Int> = []
    @State private var selectedCopyDayIDs: Set<Int> = []
    @State private var copyWeekIndex = 0
    @State private var savedToMyWorkouts = false
    @State private var savedTemplateID: UUID?
    @State private var actionNotice: String?
    @State private var stackedPauseNotice: UUID?
    @State private var collaborationInviteSending = false
    private let collaborationPartnerName: String?
    private let collaborationPartnerID: UUID?
    private let collaborationPartnerProfile: SocialProfileCard?
    private let collaborationWorkoutID: UUID?
    private let collaborationInviteSent: Bool
    private let collaborationRules: AnyView?
    /// A true invite can be sent before any exercise is added. It sends a
    /// private, editable proposal invitation rather than starting recording.
    private let onInviteToBuild: ((PlannedSession) async -> String?)?
    private let draftContext: String
    private let isNewStandaloneScratch: Bool
    private let resumeSavedScratchDraft: Bool
    private let sourceTemplateID: UUID?
    /// The caller decides where a new library workout is kept.
    private let onSaveToLibrary: ((PlannedSession) -> Void)?
    private let initialQuickAdd: String?
    private let initialFocusedBlockIndex: Int?
    private let initialFocusedExecutionStepIndex: Int?
    private let openFocusedStepEditor: Bool
    private let plannedDate: Date?
    private let initialActivity: ATHLTHPlannedWorkoutType?
    private let onScheduledTimeChanged: ((Date) -> Void)?
    private let planCopyDays: [ATHLTHPlanCopyDay]
    private let onCopyToPlan: ((String, [WorkoutTemplateBlock], UUID?, Int?, [Int], ATHLTHWorkoutPlannerExtras) -> Bool)?
    private let initialDraftSignature: String
    private let initialSourceTitle: String
    private let initialCopyBlocks: [WorkoutTemplateBlock]
    private let initialCopyRouteID: UUID?
    private let initialCopyDurationMinutes: Int?
    /// Present from advanced plan creation to edit a specific weekday
    /// without creating an unwanted shared workout template.
    private let onSaveToPlan: ((String, [WorkoutTemplateBlock], UUID?, Int?, Bool, ATHLTHWorkoutPlannerExtras) -> Bool)?
    /// Used by Coach's Add flow: schedule an edited workout without
    /// automatically saving a template in My Workouts.
    private let onAddStandalone: ((PlannedSession) -> Bool)?
    private let onSaveSharedRevision: ((PlannedSession) async -> String?)?
    private let onFinalizeSharedWorkout: ((PlannedSession) async -> String?)?
    private let onInvitePlannedFriend: ((PlannedSession, ATHLTHInlineWorkoutFriendPlan) async -> String?)?
    private let requiredInitialFriendID: UUID?
    /// The imported-session planner keeps its compact grouped Basic view in
    /// SessionEditorView. Switching modes returns the complete unsaved recipe.
    private let onValidateSave: ((PlannedSession) -> String?)?
    private let saveButtonTitle: String?
    private let quickStartFooter: ((Bool, Bool, @escaping () -> PlannedSession?) -> AnyView)?
    private let quickStartCompleted: Binding<Bool>?
    private let quickStartBusy: Bool
    private let onQuickStartOptions: (() -> Void)?
    /// An embedded iPad inspector closes itself, not the surrounding plan.
    /// All iPhone callers keep their existing sheet dismissal.
    private let onCloseInline: (() -> Void)?
    private let compactPlanWorkoutSettings: Bool
    private let planDayNavigation: ((Int) -> Void)?
    private let planHasPreviousDay: Bool
    private let planHasNextDay: Bool
    private let usesDirectTrainTogetherSetup: Bool
    /// Distinguishes an explicit Save/Cancel from an iOS sheet that vanished
    /// during backgrounding. Only the standalone scratch host supplies it.
    private let onCloseRequested: (() -> Void)?
    /// Called only for explicit destructive deletion, never for Save Draft.
    /// The host also owns a legacy resume marker, which must be removed.
    private let onDraftDiscarded: (() -> Void)?
    private let externalCloseRequest: Int
    private let onKeepEditingInline: (() -> Void)?
    private let focusedPlannerDay: Date?
    private let draftDestinationDate: Date?

    init(
        initialTitle: String = "",
        initialBlocks: [WorkoutTemplateBlock] = [],
        initialRouteID: UUID? = nil,
        initialQuickAdd: String? = nil,
        initialPhase: WorkoutPhaseKind? = nil,
        initialFocusedBlockIndex: Int? = nil,
        initialFocusedExecutionStepIndex: Int? = nil,
        openFocusedStepEditor: Bool = false,
        initialDurationOverrideMinutes: Int? = nil,
        initialExtras: ATHLTHWorkoutPlannerExtras = .init(),
        draftContext: String = "shared-template",
        resumeSavedScratchDraft: Bool = false,
        sourceTemplateID: UUID? = nil,
        plannedDate: Date? = nil,
        initialActivity: ATHLTHPlannedWorkoutType? = nil,
        initialStudioAdvanced: Bool? = nil,
        onScheduledTimeChanged: ((Date) -> Void)? = nil,
        planCopyDays: [ATHLTHPlanCopyDay] = [],
        initialCopyWeekIndex: Int = 0,
        onCopyToPlan: ((String, [WorkoutTemplateBlock], UUID?, Int?, [Int], ATHLTHWorkoutPlannerExtras) -> Bool)? = nil,
        onSaveToPlan: ((String, [WorkoutTemplateBlock], UUID?, Int?, Bool, ATHLTHWorkoutPlannerExtras) -> Bool)? = nil,
        collaborationPartnerName: String? = nil,
        collaborationPartnerID: UUID? = nil,
        collaborationPartnerProfile: SocialProfileCard? = nil,
        collaborationWorkoutID: UUID? = nil,
        collaborationInviteSent: Bool = false,
        onInviteToBuild: ((PlannedSession) async -> String?)? = nil,
        collaborationRules: AnyView? = nil,
        onAddStandalone: ((PlannedSession) -> Bool)? = nil,
        onSwitchToBasic: ((PlannedSession) -> Void)? = nil,
        onValidateSave: ((PlannedSession) -> String?)? = nil,
        saveButtonTitle: String? = nil,
        onCloseInline: (() -> Void)? = nil,
        compactPlanWorkoutSettings: Bool = false,
        planDayNavigation: ((Int) -> Void)? = nil,
        planHasPreviousDay: Bool = false,
        planHasNextDay: Bool = false,
        usesDirectTrainTogetherSetup: Bool = false,
        onCloseRequested: (() -> Void)? = nil,
        onDraftDiscarded: (() -> Void)? = nil,
        externalCloseRequest: Int = 0,
        onKeepEditingInline: (() -> Void)? = nil,
        focusedPlannerDay: Date? = nil,
        draftDestinationDate: Date? = nil,
        onSaveSharedRevision: ((PlannedSession) async -> String?)? = nil,
        onFinalizeSharedWorkout: ((PlannedSession) async -> String?)? = nil,
        initialRunEnvironment: RunEnvironment? = nil,
        quickStartFooter: ((Bool, Bool, @escaping () -> PlannedSession?) -> AnyView)? = nil,
        quickStartCompleted: Binding<Bool>? = nil,
        quickStartBusy: Bool = false,
        onQuickStartOptions: (() -> Void)? = nil,
        onInvitePlannedFriend: ((PlannedSession, ATHLTHInlineWorkoutFriendPlan) async -> String?)? = nil,
        initialFriendPlan: ATHLTHInlineWorkoutFriendPlan = .init(),
        requiredInitialFriendID: UUID? = nil,
        opensWorkoutBuilder: Bool = false,
        onSaveToLibrary: ((PlannedSession) -> Void)? = nil
    ) {
        self.onSaveToLibrary = onSaveToLibrary
        let startBlank = ATHLTHWorkoutDraftRecoveryPolicy.beginsNewStandaloneScratch(
            initialTitle: initialTitle,
            selectedActivity: initialActivity,
            createsStandalone: onAddStandalone != nil && onSaveToPlan == nil,
            sourceTemplateID: sourceTemplateID,
            initialRouteID: initialRouteID,
            focusedBlockIndex: initialFocusedBlockIndex,
            focusedExecutionStepIndex: initialFocusedExecutionStepIndex,
            opensFocusedEditor: openFocusedStepEditor
        )
        // Ignore an activity-specific seed when the athlete explicitly
        // chose "Start from scratch"; existing/saved workouts are untouched.
        let initialRecipe: [WorkoutTemplateBlock] = startBlank
            ? [] : ATHLTHWorkoutSetExpansion.collapsingLegacySets(
                in: initialBlocks
            ).map(ATHLTHFreeStrengthRecipePolicy.normalized)
        let initialMinutes = startBlank ? nil : initialDurationOverrideMinutes
        _title = State(initialValue: initialTitle)
        let preparedRecipe = usesDirectTrainTogetherSetup && initialRunEnvironment != nil
            ? initialRecipe.map { ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock($0, environment: initialRunEnvironment ?? .outdoor) }
            : initialRecipe
        _blocks = State(initialValue: ATHLTHCircuitRoundRestPolicy.normalized(preparedRecipe))
        // A newly planned workout starts at warm-up; when editing a saved
        // sequence, open its first actual phase instead of assuming main.
        _selectedPhase = State(initialValue:
            initialPhase ?? (onSaveToPlan == nil
                ? .main
                : initialRecipe.first?.resolvedPhase ?? .warmup)
        )
        _selectedRouteID = State(initialValue: initialRouteID)
        _selectedWorkoutGearIDs = State(initialValue: Set(initialExtras.gearIDs ?? []))
        _gearSelectionTouched = State(initialValue: initialExtras.gearIDs != nil)
        _selectedSpotifyPlaylist = State(initialValue: initialExtras.spotifyPlaylist)
        _spotifyAutoplayOnStart = State(initialValue: initialExtras.spotifyAutoplayOnStart)
        _spotifyIntervalTrack = State(initialValue: initialExtras.spotifyIntervalTrack)
        var initialCoachDraft = AudioCoachDraft()
        if let coach = initialExtras.audioCoachConfiguration {
            initialCoachDraft.load(configuration: coach)
        }
        _audioCoachDraft = State(initialValue: initialCoachDraft)
        _coachIsCustomized = State(
            initialValue: initialExtras.audioCoachConfiguration != nil
        )
        var initialNavigationDraft = RouteGuardianDraft()
        if let nav = initialExtras.routeAlertConfiguration {
            initialNavigationDraft.load(configuration: nav)
        }
        _routeGuardianDraft = State(initialValue: initialNavigationDraft)
        _routeIsCustomized = State(
            initialValue: initialExtras.routeAlertConfiguration != nil
        )
        var initialGhostDraft = GhostQuickStartDraft()
        if let duration = initialExtras.ghostTargetDurationSeconds,
           duration > 0 {
            initialGhostDraft.enabled = true
            initialGhostDraft.targetTimeText =
                GhostTargetTimeFormatter.string(duration)
        }
        if let updates = initialExtras.ghostUpdates {
            initialGhostDraft.updatesEnabled = updates.enabled
            initialGhostDraft.updatesConfiguration = updates
        }
        _ghostDraft = State(initialValue: initialGhostDraft)
        _intervalGhostConfiguration = State(initialValue:
            initialExtras.intervalGhostConfiguration ??
                initialRecipe.compactMap(\.intervalGhostConfiguration).first ??
                ATHLTHIntervalGhostPacer.WorkoutConfiguration())
        _manualDurationMinutes = State(initialValue: initialMinutes)
        _durationInputText = State(initialValue: (initialMinutes ??
            ATHLTHWorkoutDurationEstimator.minutes(for: initialRecipe)).map(String.init) ?? "")
        self.draftContext = draftContext
        self.isNewStandaloneScratch = startBlank
        self.resumeSavedScratchDraft = resumeSavedScratchDraft
        self.sourceTemplateID = sourceTemplateID
        self.initialQuickAdd = startBlank && initialQuickAdd != "coach" ? nil : initialQuickAdd
        self.initialFocusedBlockIndex = initialFocusedBlockIndex
        self.initialFocusedExecutionStepIndex = initialFocusedExecutionStepIndex
        self.openFocusedStepEditor = openFocusedStepEditor
        self.plannedDate = plannedDate
        self.initialActivity = initialActivity
        self.onScheduledTimeChanged = onScheduledTimeChanged
        // Every destination starts with the same overview. Only an explicit
        // builder request or restored draft can open the detailed editor.
        _studioAdvanced = State(initialValue:
            ATHLTHWorkoutOverviewPresentationPolicy.startsInBuilder(explicitRequest: opensWorkoutBuilder))
        _studioBasicRunMode = State(initialValue:
            ATHLTHBasicFreeRunPolicy.initialMode(
                blocks: initialRecipe, routeID: initialRouteID
            )
        )
        let firstRun = initialRecipe.first { $0.kind == .run }
        // Outdoors is the default, so indoors in the setup is an own choice.
        _environmentChosenManually = State(
            initialValue: usesDirectTrainTogetherSetup && initialRunEnvironment == .indoor)
        _studioBasicRunEnvironment = State(initialValue:
            initialRunEnvironment ?? (firstRun?.isIndoor == true
                ? (firstRun?.treadmillInclinePercent != nil ? .treadmill : .indoor)
                : .outdoor)
        )
        _studioBasicDate = State(initialValue:
            (plannedDate?.timeIntervalSinceReferenceDate ?? 0) > 0
                ? (plannedDate ?? Date()) : Date())
        self.planCopyDays = planCopyDays
        self.onCopyToPlan = onCopyToPlan
        _copyWeekIndex = State(initialValue: initialCopyWeekIndex)
        let originalBlocks = (try? JSONEncoder().encode(initialBlocks))?.base64EncodedString() ?? ""
        self.initialDraftSignature = initialTitle + "|" + originalBlocks +
            "|" + (initialRouteID?.uuidString ?? "") +
            "|" + String(initialMinutes ?? -1)
        self.initialSourceTitle = initialTitle
        self.initialCopyBlocks = initialRecipe
        self.initialCopyRouteID = initialRouteID
        self.initialCopyDurationMinutes = initialMinutes
        self.onSaveToPlan = onSaveToPlan
        self.onAddStandalone = onAddStandalone
        self.onSaveSharedRevision = onSaveSharedRevision
        self.onFinalizeSharedWorkout = onFinalizeSharedWorkout
        self.onInvitePlannedFriend = onInvitePlannedFriend
        self.requiredInitialFriendID = requiredInitialFriendID
        _inlineFriendPlan = State(initialValue: initialFriendPlan)
        self.onValidateSave = onValidateSave
        self.saveButtonTitle = saveButtonTitle
        self.quickStartFooter = quickStartFooter
        self.quickStartCompleted = quickStartCompleted
        self.quickStartBusy = quickStartBusy
        self.onQuickStartOptions = onQuickStartOptions
        self.onCloseInline = onCloseInline
        self.compactPlanWorkoutSettings = compactPlanWorkoutSettings
        self.planDayNavigation = planDayNavigation
        self.planHasPreviousDay = planHasPreviousDay
        self.planHasNextDay = planHasNextDay
        self.usesDirectTrainTogetherSetup = usesDirectTrainTogetherSetup
        self.onCloseRequested = onCloseRequested
        self.onDraftDiscarded = onDraftDiscarded
        self.externalCloseRequest = externalCloseRequest
        self.onKeepEditingInline = onKeepEditingInline
        self.focusedPlannerDay = focusedPlannerDay
        self.draftDestinationDate = draftDestinationDate
        self.collaborationPartnerName = collaborationPartnerName
        self.collaborationPartnerID = collaborationPartnerID
        self.collaborationPartnerProfile = collaborationPartnerProfile
        self.collaborationWorkoutID = collaborationWorkoutID
        self.collaborationInviteSent = collaborationInviteSent
        self.onInviteToBuild = onInviteToBuild
        self.collaborationRules = collaborationRules
    }

    private struct StoredWorkoutDraft: Codable {
        let signature: String
        let title: String
        let blocks: [WorkoutTemplateBlock]
        let routeID: UUID?
        let manualMinutes: Int?
        let gearIDs: [UUID]?
        let spotifyPlaylist: SpotifyPlaylistReference?
        let spotifyAutoplayOnStart: Bool?
        let spotifyIntervalTrack: ATHLTHSpotifyIntervalTrack?
        let pendingCopyDayIDs: [Int]?
        let updatedAt: Date
        // Optional additions keep previously saved drafts decodable.
        let sourceTitle: String?
        let sourceTemplateID: UUID?
        let visiblePhases: [WorkoutPhaseKind]?
        let selectedPhase: WorkoutPhaseKind?
        let studioAdvanced: Bool?
        let workoutBuilderOpen: Bool?
        let studioDate: Date?
        // Optional to keep all existing workout drafts compatible.
        let pendingExercisePicker: Bool?
        let pendingRunningPicker: Bool?
        // A deep Studio card is part of the active editor position.
        // Optional so existing user drafts still decode unchanged.
        let pendingAuxiliarySheet: String?
        let audioCoachConfiguration: WatchAudioCoachConfiguration?
        let routeAlertConfiguration: WatchRouteAlertConfiguration?
        let ghostTargetDurationSeconds: TimeInterval?
        let ghostUpdates: WatchGhostRaceAudioConfiguration?
        let intervalGhostConfiguration: ATHLTHIntervalGhostPacer.WorkoutConfiguration?
        let runningEnvironment: RunEnvironment?
        // Restore the Basic screen's actual selection, not merely its blocks.
        // Optional fields keep drafts saved by earlier releases compatible.
        let basicRunMode: String?
        let basicGoalSelected: Bool?
        let basicGhostSelected: Bool?
        let basicGoalKind: String?
        let basicGoalDistance: Int?
        let basicGoalMinutes: Int?
        let basicGoalPace: Int?
        let basicGoalZone: Int?
        let basicGhostMinutes: Int?
        let basicWorkoutTitle: String?
        // Persist Basic-generated block positions, not ephemeral editor UUIDs.
        let basicOwnedBlockIndices: [Int]?
        let pendingIntervalFormat: ATHLTHPendingIntervalFormatDraft?
        let inlineFriendPlan: ATHLTHInlineWorkoutFriendPlan?
        let environmentChosenManually: Bool?
        // Positions, because editor step IDs do not survive a restore.
        let manualEnvironmentBlockIndices: [Int]?
        let showsTrainingPlace: Bool?
        let trainingPlace: PlannedWorkoutMeetingPoint?
        let tripWarmupRouteID: UUID?
        let motionIncluded: Bool?
    }

    static func checkpointKey(userID: UUID, context: String) -> String {
        let encodedContext = Data(context.utf8).base64EncodedString()
        return "athlth.workoutBuilder.draft.v1.\(userID.uuidString).\(encodedContext)"
    }

    private var draftStorageKey: String {
        Self.checkpointKey(userID: session.profile.userID, context: draftContext)
    }

    static func focusedDayDrafts(userID: UUID, defaults: UserDefaults = .standard)
        -> [ATHLTHStudioFocusedWorkoutDraft] {
        let prefix = "athlth.workoutBuilder.draft.v1.\(userID.uuidString)."
        let scoped = "ipad-focused-day-\(userID.uuidString)-"
        return defaults.dictionaryRepresentation().keys.compactMap { key in
            guard key.hasPrefix(prefix),
                  let bytes = Data(base64Encoded: String(key.dropFirst(prefix.count))),
                  let context = String(data: bytes, encoding: .utf8),
                  context.hasPrefix(scoped),
                  let data = defaults.data(forKey: key),
                  let stored = try? JSONDecoder().decode(StoredWorkoutDraft.self, from: data),
                  let date = stored.studioDate,
                  !stored.blocks.isEmpty || !stored.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    stored.pendingIntervalFormat?.canResume(in: stored.blocks) == true
            else { return nil }
            let suffix = String(context.dropFirst(scoped.count))
            guard let activity = ATHLTHPlannedWorkoutType.defaultOrder.first(where: {
                suffix.contains("-\($0.rawValue)-") || suffix.hasSuffix("-\($0.rawValue)")
            }) else { return nil }
            return ATHLTHStudioFocusedWorkoutDraft(
                context: context, activity: activity, title: stored.title,
                date: date, updatedAt: stored.updatedAt,
                advanced: stored.workoutBuilderOpen ?? false, blockCount: stored.blocks.count
            )
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func restoreWorkoutDraft() {
        // New scratch sessions start blank. Only a caller explicitly
        // reopening the same saved draft ID may restore its prior timeline.
        guard !isNewStandaloneScratch || resumeSavedScratchDraft else { return }
        guard let data = UserDefaults.standard.data(forKey: draftStorageKey),
              let stored = try? JSONDecoder().decode(StoredWorkoutDraft.self, from: data)
        else { return }

        // The caller explicitly resumed a per-account, uniquely identified
        // scratch draft. Its original source signature may differ because the
        // old hosting Form normalizes blank titles on app recreation.
        // The unique draft context is authoritative in this one case.
        let explicitlyResumedScratch = resumeSavedScratchDraft &&
            (draftContext.hasPrefix("session-scratch.\(session.profile.userID.uuidString).") ||
             draftContext.hasPrefix("ipad-focused-day-\(session.profile.userID.uuidString)-"))
        let matchingSource = ATHLTHWorkoutDraftRecoveryPolicy.accepts(
            storedSignature: stored.signature,
            currentSignature: initialDraftSignature,
            context: draftContext,
            storedSourceTitle: stored.sourceTitle,
            currentSourceTitle: initialSourceTitle,
            storedSourceID: stored.sourceTemplateID,
            currentSourceID: sourceTemplateID,
            savedAt: stored.updatedAt
        )
        guard explicitlyResumedScratch || matchingSource else { return }
        title = stored.title
        if onInvitePlannedFriend != nil, let plan = stored.inlineFriendPlan {
            inlineFriendPlan = plan
            if let requiredInitialFriendID {
                inlineFriendPlan.friendIDs.insert(requiredInitialFriendID)
                inlineFriendPlan.isVisible = true
            }
        }
        blocks = ATHLTHCircuitRoundRestPolicy.normalized(
            ATHLTHWorkoutSetExpansion.collapsingLegacySets(
                in: stored.blocks
            ).map(ATHLTHFreeStrengthRecipePolicy.normalized)
        )
        selectedRouteID = stored.routeID
        selectedWorkoutGearIDs = Set(stored.gearIDs ?? [])
        gearSelectionTouched = stored.gearIDs != nil
        selectedSpotifyPlaylist = stored.spotifyPlaylist
        spotifyAutoplayOnStart = stored.spotifyAutoplayOnStart
        spotifyIntervalTrack = stored.spotifyIntervalTrack
        if let config = stored.audioCoachConfiguration {
            audioCoachDraft.load(configuration: config)
            coachIsCustomized = true
        }
        if let config = stored.routeAlertConfiguration {
            routeGuardianDraft.load(configuration: config)
            routeIsCustomized = true
        }
        if let duration = stored.ghostTargetDurationSeconds, duration > 0 {
            ghostDraft.enabled = true
            ghostDraft.targetTimeText = GhostTargetTimeFormatter.string(duration)
        }
        if let updates = stored.ghostUpdates {
            ghostDraft.updatesConfiguration = updates
            ghostDraft.updatesEnabled = updates.enabled
        }
        if let intervalGhost = stored.intervalGhostConfiguration, intervalGhost.isValid {
            intervalGhostConfiguration = intervalGhost
        }
        manualDurationMinutes = stored.manualMinutes
        durationInputText = (stored.manualMinutes ??
            ATHLTHWorkoutDurationEstimator.minutes(for: stored.blocks)).map(String.init) ?? ""
        pendingCopyDayIDs = Set(stored.pendingCopyDayIDs ?? [])
        if let visible = stored.visiblePhases {
            studioVisiblePhases = Set(visible)
        } else {
            // Restore old snapshots without inventing new empty categories.
            studioVisiblePhases = Set(stored.blocks.map(\.resolvedPhase))
        }
        selectedPhase = stored.selectedPhase ?? selectedPhase
        // Legacy global Advanced preference must not reopen the builder.
        studioAdvanced = ATHLTHWorkoutOverviewPresentationPolicy.startsInBuilder(
            explicitRequest: studioAdvanced, restoredBuilderOpen: stored.workoutBuilderOpen
        )
        if let restored = stored.studioDate,
           restored.timeIntervalSinceReferenceDate > 0 {
            let restoredTime = focusedPlannerDay.map {
                ATHLTHStudioDayChangePolicy.timeOnDay(restored, day: $0)
            } ?? restored
            studioBasicDate = restoredTime
            onScheduledTimeChanged?(restoredTime)
        }
        if initialActivity == .running {
            studioBasicRunMode = ATHLTHBasicFreeRunPolicy.restoredMode(
                blocks: blocks, routeID: selectedRouteID,
                previouslySelected: stored.basicRunMode.flatMap(
                    RunQuickStartMode.init(rawValue:)
                )
            )
            studioBasicGoalSelected = stored.basicGoalSelected ?? false
            studioBasicGhostSelected = stored.basicGhostSelected ?? false
            studioBasicGoalKind = stored.basicGoalKind
                .flatMap(ATHLTHBasicRunGoalKind.init(rawValue:)) ?? .distance
            studioBasicGoalDistance = stored.basicGoalDistance ?? studioBasicGoalDistance
            studioBasicGoalMinutes = stored.basicGoalMinutes ?? studioBasicGoalMinutes
            studioBasicGoalPace = stored.basicGoalPace ?? studioBasicGoalPace
            studioBasicGoalZone = stored.basicGoalZone ?? studioBasicGoalZone
            studioBasicGhostMinutes = stored.basicGhostMinutes ?? studioBasicGhostMinutes
            studioBasicWorkoutTitle = stored.basicWorkoutTitle
            if let positions = stored.basicOwnedBlockIndices {
                studioBasicOwnedBlockIDs = Set(positions.compactMap { index in
                    blocks.indices.contains(index) ? blocks[index].editorDragID : nil
                })
            }
        }
        if initialActivity == .running && !usesDirectTrainTogetherSetup {
            studioBasicRunEnvironment = stored.runningEnvironment ??
                stored.blocks.first(where: { $0.kind == .run }).map { block in
                    block.isIndoor == true
                        ? (block.treadmillInclinePercent != nil ? .treadmill : .indoor)
                        : .outdoor
                } ?? studioBasicRunEnvironment
        }
        environmentChosenManually = stored.environmentChosenManually ?? false
        manualEnvironmentStepIDs = Set((stored.manualEnvironmentBlockIndices ?? []).compactMap { index in
            blocks.indices.contains(index) ? blocks[index].editorDragID : nil
        })
        showsTrainingPlace = stored.showsTrainingPlace ?? (stored.trainingPlace != nil)
        overviewTrainingPlace = stored.trainingPlace
        tripWarmupRouteID = stored.tripWarmupRouteID
        motionIncluded = stored.motionIncluded
        if environmentChosenManually, let chosen = stored.runningEnvironment {
            studioBasicRunEnvironment = chosen
        }
        resumeExercisePickerAfterWake = stored.pendingExercisePicker ?? false
        resumeRunningPickerAfterWake = stored.pendingRunningPicker ?? false
        resumeAuxiliarySheetAfterWake = stored.pendingAuxiliarySheet
        if let interval = stored.pendingIntervalFormat, interval.canResume(in: blocks) {
            pendingIntervalFormat = interval
            resumeAuxiliarySheetAfterWake = ATHLTHPendingIntervalFormatDraft.presentationKey
        }
        collapsedGroupIDs = []
        removeStackedPauses()
        draftRestored = true
        draftNotice = true
    }


    /// Preserve the actual child sheet instead of returning to Studio.
    /// The work recipe is saved independently and always restored first.
    private var activeAuxiliarySheetKey: String? {
        if newIntervalFormat != nil, pendingIntervalFormat != nil {
            return ATHLTHPendingIntervalFormatDraft.presentationKey
        }
        if selectedWorkoutExtra == .basicExercise, let ids = selectedBasicTargetBlockIDs {
            let positions = blocks.indices.filter { ids.contains(blocks[$0].editorDragID) }
            if !positions.isEmpty {
                return "basicExercise:" + positions.map { String($0) }.joined(separator: ",")
            }
        }
        if let extra = selectedWorkoutExtra { return "extra:" + extra.rawValue }
        if let selection = studioStepEditorSelection,
           let index = selection.index(in: blocks) {
            return "step:" + String(index)
        }
        if let block = selectedExerciseInfo,
           let index = blocks.firstIndex(where: { $0.editorDragID == block.editorDragID }) {
            return "exerciseInfo:" + String(index)
        }
        if showingBlockPicker { return blockPickerPage.rawValue }
        if showingSavedWorkoutPicker { return "savedWorkoutPicker" }
        if showingStudioRoutePicker { return "routePicker" }
        if showingStudioRouteBuilder { return "routeBuilder" }
        if showingCopyPicker { return "copyPicker" }
        if showingWorkoutReview { return "workoutReview" }
        return nil
    }

    private func resumeAuxiliarySheetIfNeeded() {
        guard draftActive, !draftFinished, scenePhase == .active,
              let key = resumeAuxiliarySheetAfterWake else { return }

        switch key {
        case "blockPicker", "blockPickerFormats", "blockPickerIntervalPresets":
            blockPickerPage = ATHLTHBlockPickerPage(rawValue: key) ?? .all
            showingBlockPicker = true
        case "savedWorkoutPicker": showingSavedWorkoutPicker = true
        case "routePicker": showingStudioRoutePicker = true
        case "routeBuilder": showingStudioRouteBuilder = true
        case "copyPicker": showingCopyPicker = true
        case "workoutReview": showingWorkoutReview = true
        case "extra:planWithFriend": openInlineFriendPlan()
        case ATHLTHPendingIntervalFormatDraft.presentationKey:
            newIntervalFormat = pendingIntervalFormat
        default:
            if key.hasPrefix("basicExercise:") {
                let parts = key.dropFirst("basicExercise:".count).split(separator: ",")
                let indices = parts.compactMap { Int($0) }
                if !indices.isEmpty, indices.count == parts.count,
                   indices.allSatisfy({ blocks.indices.contains($0) }) {
                    let selected = indices.map { blocks[$0] }
                    if selected.contains(where: { $0.kind == .run }) &&
                       selected.allSatisfy({ $0.kind == .run || $0.kind == .rest }) {
                        selectedBasicTargetBlockIDs = Set(selected.map(\.editorDragID))
                        selectedBasicExerciseTitle = ATHLTHCompoundExerciseCatalog.fourByFourRecovery(selected) != nil
                            ? tr("4 × 4 intervals", "4 × 4 intervaller")
                            : (selected.first?.title ?? tr("Exercise", "Øvelse"))
                        selectedWorkoutExtra = .basicExercise
                    }
                }
            } else if key.hasPrefix("extra:"),
               let extra = ATHLTHWorkoutExtraDestination(
                   rawValue: String(key.dropFirst("extra:".count))
               ) {
                // A legacy unscoped exercise checkpoint must not edit an
                // arbitrary first block after restoration.
                if extra != .basicExercise &&
                    (extra != .motion || canOpenMotionSettings) &&
                    (extra != .friendMeetingPoint || inlineFriendPlan.physicalMeetup && inlineFriendPlan.hasFriends && showsInlineFriendPlanning) {
                    selectedWorkoutExtra = extra
                }
            } else if key.hasPrefix("step:"),
                      let index = Int(key.dropFirst("step:".count)),
                      blocks.indices.contains(index) {
                openStudioStepEditor(blockID: blocks[index].editorDragID)
            } else if key.hasPrefix("exerciseInfo:"),
                      let index = Int(key.dropFirst("exerciseInfo:".count)),
                      blocks.indices.contains(index) {
                selectedExerciseInfo = blocks[index]
            }
        }
        resumeAuxiliarySheetAfterWake = nil
        persistWorkoutDraft()
    }

    /// Coalesce rapid text and stepper edits so JSON encoding and UserDefaults
    /// I/O do not compete with scrolling and exercise card updates.
    /// The scene-background, close and explicit-save paths still flush instantly.
    private func scheduleWorkoutDraftCheckpoint() {
        guard !reorderInProgress else { return }
        guard draftActive, !draftFinished else { return }
        pendingDraftCheckpoint?.cancel()
        pendingDraftCheckpoint = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(280))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            persistWorkoutDraft()
        }
    }

    private func persistWorkoutDraft() {
        if quickStartCompleted?.wrappedValue == true {
            draftFinished = true
            pendingDraftCheckpoint?.cancel()
            pendingDraftCheckpoint = nil
            UserDefaults.standard.removeObject(forKey: draftStorageKey)
            return
        }
        guard draftActive, !draftFinished else { return }
        pendingDraftCheckpoint?.cancel()
        pendingDraftCheckpoint = nil
        let signpost = ATHLTHPerformance.begin("WorkoutDraftCheckpoint")
        defer { ATHLTHPerformance.end("WorkoutDraftCheckpoint", id: signpost) }
        // Save on edits and when locking the device, not only on explicit Save.
        let snapshot = StoredWorkoutDraft(
            signature: initialDraftSignature,
            title: title,
            blocks: blocks,
            routeID: selectedRouteID,
            manualMinutes: manualDurationMinutes,
            gearIDs: gearSelectionTouched ? Array(selectedWorkoutGearIDs) : nil,
            spotifyPlaylist: selectedSpotifyPlaylist,
            spotifyAutoplayOnStart: spotifyAutoplayOnStart,
            spotifyIntervalTrack: spotifyIntervalTrack,
            pendingCopyDayIDs: Array(pendingCopyDayIDs).sorted(),
            updatedAt: Date(),
            sourceTitle: initialSourceTitle,
            sourceTemplateID: sourceTemplateID,
            visiblePhases: WorkoutPhaseKind.allCases.filter {
                studioVisiblePhases.contains($0)
            },
            selectedPhase: selectedPhase,
            studioAdvanced: studioAdvanced,
            workoutBuilderOpen: studioAdvanced,
            studioDate: studioBasicDate,
            pendingExercisePicker: showingExercisePicker || resumeExercisePickerAfterWake,
            pendingRunningPicker: showingRunningExercisePicker || resumeRunningPickerAfterWake,
            pendingAuxiliarySheet: activeAuxiliarySheetKey ??
                resumeAuxiliarySheetAfterWake,
            audioCoachConfiguration: currentAudioCoachConfiguration,
            routeAlertConfiguration: routeIsCustomized
                ? routeGuardianDraft.configuration : nil,
            ghostTargetDurationSeconds: quickStartFooter != nil && !ghostDraft.enabled
                ? nil : ghostDraft.targetDuration,
            ghostUpdates: ghostDraft.enabled
                ? ghostDraft.resolvedUpdates(
                    fallback: settings.ghostRaceAudioConfiguration
                  ) : nil,
            intervalGhostConfiguration: intervalGhostConfiguration.isValid
                ? intervalGhostConfiguration : nil,
            runningEnvironment: initialActivity == .running || usesDirectTrainTogetherSetup || environmentChosenManually
                ? studioBasicRunEnvironment : nil,
            basicRunMode: initialActivity == .running ? studioBasicRunMode.rawValue : nil,
            basicGoalSelected: initialActivity == .running ? studioBasicGoalSelected : nil,
            basicGhostSelected: initialActivity == .running ? studioBasicGhostSelected : nil,
            basicGoalKind: initialActivity == .running ? studioBasicGoalKind.rawValue : nil,
            basicGoalDistance: initialActivity == .running ? studioBasicGoalDistance : nil,
            basicGoalMinutes: initialActivity == .running ? studioBasicGoalMinutes : nil,
            basicGoalPace: initialActivity == .running ? studioBasicGoalPace : nil,
            basicGoalZone: initialActivity == .running ? studioBasicGoalZone : nil,
            basicGhostMinutes: initialActivity == .running ? studioBasicGhostMinutes : nil,
            basicWorkoutTitle: initialActivity == .running ? studioBasicWorkoutTitle : nil,
            basicOwnedBlockIndices: initialActivity == .running
                ? blocks.indices.filter {
                    studioBasicOwnedBlockIDs.contains(blocks[$0].editorDragID)
                  } : nil,
            pendingIntervalFormat: pendingIntervalFormat,
            inlineFriendPlan: onInvitePlannedFriend != nil && inlineFriendPlan.isVisible ? inlineFriendPlan : nil,
            environmentChosenManually: environmentChosenManually,
            manualEnvironmentBlockIndices: blocks.indices.filter {
                manualEnvironmentStepIDs.contains(blocks[$0].editorDragID)
            },
            showsTrainingPlace: showsTrainingPlace,
            trainingPlace: overviewTrainingPlace,
            tripWarmupRouteID: tripWarmupRouteID,
            motionIncluded: motionIncluded
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: draftStorageKey)
    }

    private var editorDestination: ATHLTHWorkoutEditorDestination {
        .resolve(quickStart: quickStartFooter != nil,
            sharedRevision: onSaveSharedRevision != nil,
            sharedDraft: onFinalizeSharedWorkout != nil || collaborationWorkoutID != nil ||
                usesDirectTrainTogetherSetup,
            plan: onSaveToPlan != nil, standalone: onAddStandalone != nil)
    }

    private var effectiveSavedWorkoutScope: ATHLTHWorkoutLibraryActivityScope {
        ATHLTHWorkoutLibraryActivityScope.editorSelection(
            requested: savedWorkoutActivityScope, activity: initialActivity,
            advanced: studioAdvanced, planned: true
        )
    }
    private var usesAdvancedColors: Bool { studioAdvanced }
    private var studioInk: Color {
        usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink
    }
    private var studioAccent: Color {
        usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze
    }
    private var studioBackground: Color {
        usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHTrainDesign.canvas
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var hasRunning: Bool {
        blocks.contains { $0.kind == .run && !ATHLTHTripWarmup.isJourney($0) }
    }

    private var hasOutdoorCardio: Bool {
        blocks.contains {
            $0.kind == .run && !$0.isActiveRecovery && $0.isIndoor != true &&
                !ATHLTHRunningLibraryExerciseAdapter.isTreadmill($0) &&
                !ATHLTHTripWarmup.isJourney($0)
        }
    }

    private var hasWalking: Bool {
        blocks.contains { $0.kind == .run && $0.cardioActivity == .walking && !ATHLTHTripWarmup.isJourney($0) }
    }

    private var hasActualRunning: Bool {
        blocks.contains { $0.kind == .run && $0.cardioActivity != .walking && !ATHLTHTripWarmup.isJourney($0) }
    }

    private var hasStrength: Bool {
        blocks.contains(where: { $0.kind == .exercise })
    }

    /// A planned mixed recipe does not need a placeholder strength station
    /// before exposing its strength forms or importing a complete workout.
    private var allowsMixedRunningContent: Bool {
        ATHLTHStudioContentPolicy.allowsMixedPlannedContent(
            planned: true, activity: initialActivity)
    }

    private var mayInsertStrengthModes: Bool {
        if allowsMixedRunningContent { return true }
        return ATHLTHStrengthModeAvailability.canCreate(
            initialActivity: initialActivity, containsStrength: hasStrength
        )
    }

    private var hasStrengthGroupsInNonStrengthWorkout: Bool {
        // Basic may import a full library strength workout even when its
        // original quick-choice category was walking or mixed.
        if (!studioAdvanced || allowsMixedRunningContent) { return false }
        guard let activity = initialActivity, activity != .strength else {
            return false
        }
        return blocks.contains { $0.groupKind?.isStrengthGroup == true }
    }

    private var hasCycling: Bool {
        blocks.contains { $0.kind == .note && $0.activityTag == "cycling"
            && ($0.durationSeconds ?? 0) > 0 }
    }

    private var hasTimedWellness: Bool {
        blocks.contains { $0.kind == .note && $0.wellnessKind != nil
            && ($0.durationSeconds ?? 0) > 0 }
    }

    // The same phase-aware classifier is used by plans, library and sharing.
    // Individual activity flags above still drive the actual editor controls.
    private var activityProfile: ATHLTHUnifiedActivityProfile {
        ATHLTHUnifiedActivityProfile(blocks: blocks,
            fallbackKind: blocks.isEmpty ? .custom : (initialActivity?.scratchWorkoutKind ?? .custom))
    }

    private var category: String { activityProfile.category }

    private var categoryTitle: String {
        switch category {
        case "hybrid": return tr("Hybrid", "Hybrid")
        case "running", "treadmill": return tr("Running", "Løping")
        case "walking": return tr("Walking", "Gåing")
        case "cycling": return tr("Cycling", "Sykling")
        case "strength": return tr("Strength", "Styrke")
        case "mobility": return tr("Mobility", "Mobilitet")
        case "recovery": return tr("Recovery", "Restitusjon")
        default: return tr("Custom", "Egendefinert")
        }
    }

    /// A free cardio segment advances manually, even when followed by
    /// strength or an interval. Calendar estimates must not become targets.
    private var containsOpenCardio: Bool {
        blocks.contains {
            $0.kind == .run && !$0.isRestOrActiveRecovery &&
            $0.groupID == nil && $0.executionGroupID == nil &&
            ($0.durationSeconds ?? 0) == 0 && ($0.distanceMeters ?? 0) == 0
        }
    }

    private var quickStartOpenStrength: Bool {
        quickStartFooter != nil && initialActivity == .strength && blocks.isEmpty
    }

    private var containsExplicitRoute: Bool {
        blocks.contains { $0.kind == .run && $0.routeID != nil }
    }

    private var canSave: Bool {
        guard !blocks.exceedsExecutionLimit else { return false }
        let routeDistanceGoal = activeRouteID != nil &&
            blocks.contains { $0.kind == .run &&
                ($0.distanceMeters ?? 0) > 0 &&
                $0.isIndoor != true }
        // A distance-based outdoor route is a complete planned workout,
        // even without an estimated finishing time.
        let advancedFreeRun = containsOpenCardio
        let basicFreeRun = !studioAdvanced &&
            initialActivity == .running && studioBasicRunMode == .free &&
            (blocks.isEmpty || ATHLTHBasicFreeRunPolicy.isFreeRunning(blocks))
        return (hasRunning || hasStrength || hasCycling ||
                hasTimedWellness || basicFreeRun || quickStartOpenStrength) &&
            !hasIncompleteStrengthGroup &&
            !hasInvalidDropSetWeights &&
            !hasStrengthGroupsInNonStrengthWorkout &&
            (!editorDestination.requiresCalendarEstimate || resolvedDurationMinutes != nil ||
             routeDistanceGoal || basicFreeRun || advancedFreeRun || quickStartOpenStrength)
    }

    private var hasIncompleteStrengthGroup: Bool {
        var groups: [UUID: (kind: WorkoutBlockGroupKind, count: Int)] = [:]
        for block in blocks {
            guard let id = block.groupID, let kind = block.groupKind,
                  kind.isStrengthGroup else { continue }
            if groups[id] == nil { groups[id] = (kind, 0) }
            if block.kind == .exercise { groups[id]?.count += 1 }
        }
        return groups.values.contains { $0.count < $0.kind.minimumStrengthExercises }
    }

    /// A drop set must have strictly decreasing *planned* weights.
    /// Do not silently invent load values or treat identical weights as a drop.
    private var hasInvalidDropSetWeights: Bool {
        var groups: [UUID: [WorkoutTemplateBlock]] = [:]
        for block in blocks {
            guard block.groupKind == .dropSet, let id = block.groupID else { continue }
            if groups[id] == nil { groups[id] = [] }
            if block.kind == .exercise { groups[id, default: []].append(block) }
        }
        return groups.values.contains { stages in
            guard stages.count >= 2 else { return true }
            let loads = stages.compactMap(\.targetWeightKilograms)
            guard loads.count == stages.count,
                  loads.allSatisfy({ $0.isFinite && $0 > 0 })
            else { return true }
            return zip(loads, loads.dropFirst()).contains { first, next in
                next >= first
            }
        }
    }

    private var timelineStarts: [Int] {
        blocks.indices.filter { index in
            guard index > 0, let id = blocks[index].groupID else { return true }
            return blocks[index - 1].groupID != id
        }
    }

    private struct TimelineSection: Identifiable {
        let id: UUID
        let start: Int
        let position: Int
    }

    private struct TimelineGroupMember: Identifiable {
        let id: UUID
        let index: Int
    }

    private func sectionID(at index: Int) -> UUID {
        blocks[index].groupID ?? blocks[index].editorDragID
    }

    private var timelineSections: [TimelineSection] {
        timelineStarts.enumerated().map { position, index in
            TimelineSection(id: sectionID(at: index),
                            start: index, position: position)
        }
    }

    private func moveDraggedSection(_ draggedID: UUID, over targetID: UUID) {
        let sections = timelineSections
        guard let from = sections.firstIndex(where: { $0.id == draggedID }),
              let target = sections.firstIndex(where: { $0.id == targetID }),
              from != target else { return }
        guard blocks.indices.contains(sections[from].start),
              blocks.indices.contains(sections[target].start) else { return }
        // Visual group IDs represent whole interval/superset sections, not
        // the editorDragID of an individual block. Resolve both to the first
        // canonical member before invoking the shared relocation policy.
        let sourceBlock = blocks[sections[from].start]
        let targetBlock = blocks[sections[target].start]
        let moved = ATHLTHStudioBlockReorder.moving(
            sourceBlock.editorDragID,
            to: targetBlock.resolvedPhase,
            over: targetBlock.editorDragID,
            in: blocks
        )
        guard moved != blocks else { return }
        withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.86)) {
            blocks = moved
            expandedBlockIndex = nil
        }
    }

    /// Exercises inside a superset/interval can be moved only within that
    /// same group; dragging across its boundary never breaks group membership.
    private func moveDraggedGroupMember(_ draggedID: UUID, over targetID: UUID) {
        guard let source = blocks.firstIndex(where: { $0.editorDragID == draggedID }),
              let target = blocks.firstIndex(where: { $0.editorDragID == targetID }),
              source != target,
              let group = blocks[source].groupID,
              blocks[target].groupID == group,
              // Keep an end-of-round recovery at the end of the group.
              // Stations themselves can be reordered freely.
              blocks[source].kind == .exercise,
              blocks[target].kind == .exercise else { return }
        withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.86)) {
            let moved = blocks.remove(at: source)
            blocks.insert(moved, at: target)
            resequence()
            expandedBlockIndex = nil
        }
    }

    private func groupIndices(startingAt start: Int) -> [Int] {
        guard blocks.indices.contains(start), let id = blocks[start].groupID else {
            return [start]
        }
        var index = start
        while blocks.indices.contains(index), blocks[index].groupID == id {
            index += 1
        }
        return Array(start..<index)
    }

    private struct DurationProjectionKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let walking: Bool
    }

    private var knownDurationMinutes: Int? {
        let key = DurationProjectionKey(blocks: blocks, walking: initialActivity == .walking)
        return durationMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("WorkoutDurationProjection")
            defer { ATHLTHPerformance.end("WorkoutDurationProjection", id: signpost) }
            return ATHLTHWorkoutDurationEstimator.previewMinutes(
                for: key.blocks, defaultActivity: key.walking ? .walking : .running)
        }
    }

    private var activeRouteID: UUID? {
        let routeTitle = session.workoutRoute(selectedRouteID)?.title
        return ATHLTHPlannedRoutePreviewPolicy.activeRouteID(
            selectedRouteID: selectedRouteID,
            routeTitle: routeTitle,
            blocks: blocks
        )
    }

    private var activeRoute: TrainingRoute? {
        guard let id = activeRouteID else { return nil }
        return session.workoutRoute(id)
    }

    private var resolvedDurationMinutes: Int? {
        manualDurationMinutes ?? knownDurationMinutes
    }

    /// Populate default settings only once; opening another editor does not
    /// overwrite choices already made in this workout draft.
    private var coachStandardActivity: ATHLTHCoachStandardActivity? {
        if hasActualRunning && hasStrength { return .hybrid }
        switch initialActivity {
        case .running: return .running
        case .walking: return .walking
        case .strength: return .strength
        default:
            if hasStrength { return .strength }
            if hasActualRunning { return .running }
            if hasWalking { return .walking }
            return nil
        }
    }

    private func loadGuidanceDefaultsIfNeeded() {
        guard !guidanceDefaultsLoaded else { return }
        guidanceDefaultsLoaded = true
        if !coachIsCustomized {
            audioCoachDraft.load(from: settings, standardActivity: coachStandardActivity, usingPreferred: true)
        }
        if !routeIsCustomized {
            routeGuardianDraft.load(from: settings)
        }
        if ghostDraft.updatesConfiguration == nil {
            ghostDraft.updatesConfiguration = settings.ghostRaceAudioConfiguration
            ghostDraft.updatesEnabled = settings.ghostRaceAudioEnabled
        }
    }

    private var currentAudioCoachConfiguration: WatchAudioCoachConfiguration? {
        guard coachIsCustomized else { return nil }
        return audioCoachDraft.configuration(
            routeDistanceMeters: activeRoute.map {
                $0.distanceKilometers * 1_000
            },
            maximumHeartRateBPM:
                session.onboardingProfile?.maximumHeartRateBPM.map(Double.init)
        )
    }

    private func openAudioCoach() {
        loadGuidanceDefaultsIfNeeded()
        if !coachIsCustomized {
            audioCoachDraft.load(from: settings, standardActivity: coachStandardActivity, usingPreferred: true)
        } else {
            audioCoachDraft.standardActivity = coachStandardActivity
        }
        coachIsCustomized = true
        // Choosing it turns it on. The switch inside turns it off again.
        audioCoachDraft.enabled = true
        selectedWorkoutExtra = .audioCoach
    }

    // Train Together has already collected friends, meetup mode and place
    // before entering the shared workout editor. Keep those values for the
    // invite payload, but do not present a second configuration surface.
    private var showsInlineFriendPlanning: Bool {
        onInvitePlannedFriend != nil && !usesDirectTrainTogetherSetup && requiredInitialFriendID == nil
    }

    private var canOpenMotionSettings: Bool {
        session.signedIn && !session.previewModeEnabled
    }

    private func openWorkoutExtra(_ kind: ATHLTHWorkoutExtraKind) {
        switch kind {
        case .audioCoach:
            openAudioCoach()
        case .spotify:
            selectedWorkoutExtra = .spotify
        case .ghostRace:
            loadGuidanceDefaultsIfNeeded()
            if ghostDraft.targetTimeText.isEmpty {
                ghostDraft.load(route: activeRoute, settings: settings)
            }
            selectedWorkoutExtra = .ghostRace
        case .navigation:
            guard activeRouteID != nil else { return }
            loadGuidanceDefaultsIfNeeded()
            routeIsCustomized = true
            routeGuardianDraft.enabled = true
            selectedWorkoutExtra = .navigation
        }
    }

    private func removeWorkoutExtra(_ kind: ATHLTHWorkoutExtraKind) {
        switch kind {
        case .audioCoach:
            loadGuidanceDefaultsIfNeeded()
            coachIsCustomized = true
            audioCoachDraft.enabled = false
        case .spotify:
            selectedSpotifyPlaylist = nil
            spotifyAutoplayOnStart = false
            spotifyIntervalTrack = nil
        case .ghostRace:
            studioBasicGhostSelected = false
            ghostDraft.enabled = false
            intervalGhostConfiguration.isEnabled = false
        case .navigation:
            loadGuidanceDefaultsIfNeeded()
            routeIsCustomized = true
            routeGuardianDraft.enabled = false
        }
        persistWorkoutDraft()
    }

    private var activeWorkoutExtras: [ATHLTHActiveWorkoutExtra] {
        let quickStart = quickStartFooter != nil
        let followsSettings = !quickStart && !editorDestination.isShared
        var extras: [ATHLTHActiveWorkoutExtra] = []
        if session.canAccess(.audioCoach), ATHLTHActiveWorkoutExtraPolicy.isActive(
            // Listed whenever it will speak, also in a workout with others.
            chosen: coachIsCustomized, enabled: audioCoachDraft.enabled,
            followsSettings: true,
            settingsEnabled: coachStandardActivity.map { settings.audioCoachIsStandard($0) } ?? false) {
            extras.append(.init(kind: .audioCoach))
        }
        if activeRoute != nil, ATHLTHActiveWorkoutExtraPolicy.isActive(
            chosen: routeIsCustomized, enabled: routeGuardianDraft.enabled,
            followsSettings: followsSettings, settingsEnabled: settings.routeAlertsEnabled) {
            extras.append(.init(kind: .navigation, detail: routeIsCustomized ? nil : tr("From Settings", "Fra Innstillinger")))
        }
        let routeGhost = activeRoute != nil && ghostDraft.targetDuration != nil
        if routeGhost || (intervalGhostConfiguration.isEnabled && intervalGhostConfiguration.isValid) {
            extras.append(.init(kind: .ghostRace, detail: routeGhost ? ghostDraft.targetTimeText : nil))
        }
        // A playlist that will not start by itself does nothing in a quick start.
        let playlist = spotifyAutoplayOnStart == true || !quickStart ? selectedSpotifyPlaylist : nil
        if playlist != nil || spotifyIntervalTrack != nil {
            extras.append(.init(kind: .spotify, detail: playlist.map {
                $0.name + (spotifyAutoplayOnStart == true ? "" : " · " + tr("does not start by itself", "starter ikke av seg selv"))
            } ?? tr("Music in intervals", "Musikk i intervaller")))
        }
        return extras
    }

    /// Sits at the bottom of the overview, right above the Coach actions.
    /// Type-erased: this editor is already at the limit of nested view types.
    private var workoutGearSection: AnyView {
        guard basicHasStandaloneGear else { return AnyView(EmptyView()) }
        return AnyView(
            ATHLTHOverviewGearCard(
                selectedGearIDs: $selectedWorkoutGearIDs,
                activity: initialActivity == .walking ? .walking : initialActivity == .strength ? .strength : .running,
                fillsInDefault: !gearSelectionTouched
            )
            .accessibilityIdentifier("athlth-basic-workout-gear")
        )
    }

    /// Last in the overview, right above the Coach actions.
    /// Add-ons can be chosen before the first exercise, and are listed at once.
    private var activeWorkoutExtrasSection: AnyView {
        AnyView(
            ATHLTHActiveWorkoutExtrasCard(
                extras: activeWorkoutExtras,
                workoutIsEmpty: blocks.isEmpty,
                motionIncluded: canOpenMotionSettings && motionIncluded == true,
                onOpen: openWorkoutExtra, onRemove: removeWorkoutExtra,
                onOpenMotion: { selectedWorkoutExtra = .motion },
                onRemoveMotion: {
                    motionIncluded = false
                    persistWorkoutDraft()
                })
        )
    }

    /// Choosing a playlist for a quick start is choosing to play it.
    private var workoutPlaylistBinding: Binding<SpotifyPlaylistReference?> {
        Binding(get: { selectedSpotifyPlaylist }, set: { playlist in
            if quickStartFooter != nil, let playlist, playlist != selectedSpotifyPlaylist {
                spotifyAutoplayOnStart = true
            }
            selectedSpotifyPlaylist = playlist
        })
    }

    private var workoutExtrasMenu: some View {
        ATHLTHWorkoutExtrasMenu(
            onGear: { selectedWorkoutExtra = .gear },
            onPlanWithFriend: openInlineFriendPlan,
            onSpotify: { selectedWorkoutExtra = .spotify },
            onAudioCoach: openAudioCoach,
            onGhostRace: { openWorkoutExtra(.ghostRace) },
            onNavigation: { openWorkoutExtra(.navigation) },
            showsNavigation: activeRouteID != nil,
            showsGear: studioAdvanced || !basicHasStandaloneGear,
            showsExpandedLabel: false,
            showsPlanWithFriend: showsInlineFriendPlanning,
            showsGhostRace: !editorDestination.isShared &&
                (studioAdvanced || initialActivity == .running || hasActualRunning),
            watchStartingScreen: draftContext.hasPrefix("quick-run-")
                ? $quickRunWatchCompetitionStart : nil,
            onQuickStartOptions: onQuickStartOptions,
            onMotion: canOpenMotionSettings ? {
                motionIncluded = true
                selectedWorkoutExtra = .motion
                persistWorkoutDraft()
            } : nil,
            usesCompactHeaderLabel: true
        )
    }

    var body: some View {
        if ATHLTHDeviceRole.isIPad {
            AnyView(workoutEditorNavigation.presentationSizing(wideLibraryPickerSizing))
        } else {
            AnyView(workoutEditorNavigation)
        }
    }

    private var workoutEditorNavigation: some View {
        NavigationStack {
            editorWithDraftLifecycle
        }
        .environment(\.athlthAdvancedWorkoutColors, usesAdvancedColors)
        .interactiveDismissDisabled(collaborationInviteSending)
        .overlay(alignment: .top) { stackedPauseBanner }
        .task(id: stackedPauseNotice) { await clearStackedPauseNotice() }
        .sheet(isPresented: $showingWorkoutReview) {
            ATHLTHWorkoutReviewSheet(
                title: workoutSnapshot().title,
                blocks: blocks,
                routeTitle: activeRoute?.title,
                fallbackDurationMinutes: resolvedDurationMinutes
            )
        }
    }

    private var stackedPauseText: String {
        tr("Two pauses can't follow each other, so one was left out.",
           "Det kan ikke være to pauser etter hverandre, så den ene ble utelatt.")
    }

    @ViewBuilder
    private var stackedPauseBanner: some View {
        if stackedPauseNotice != nil {
            Label(stackedPauseText, systemImage: "pause.circle")
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .allowsHitTesting(false)
                .accessibilityIdentifier("athlth-stacked-pause-notice")
        }
    }

    private func clearStackedPauseNotice() async {
        guard stackedPauseNotice != nil else { return }
        UIAccessibility.post(notification: .announcement, argument: stackedPauseText)
        do { try await Task.sleep(for: .seconds(4)) } catch { return }
        stackedPauseNotice = nil
    }

    private func keepDraftAndClose() {
        persistWorkoutDraft()
        closeAfterDraftDecision = true
        showingDiscardConfirmation = false
    }

    private func discardDraftAndClose() {
        // Stop every scheduled and onDisappear write before removing the
        // one active checkpoint. Other dates and drafts are unaffected.
        draftFinished = true
        pendingDraftCheckpoint?.cancel()
        pendingDraftCheckpoint = nil
        UserDefaults.standard.removeObject(forKey: draftStorageKey)
        onDraftDiscarded?()
        closeAfterDraftDecision = true
        showingDiscardConfirmation = false
    }

    /// The parent Coach plan owns the draft. Closing a nested editor without
    /// saving must return to the unchanged plan, not start a second exit flow.
    private func closeCoachProposalEditor() {
        draftFinished = true
        pendingDraftCheckpoint?.cancel()
        pendingDraftCheckpoint = nil
        UserDefaults.standard.removeObject(forKey: draftStorageKey)
        closeWorkoutEditor()
    }

    private func closeWorkoutEditor() {
        onCloseRequested?()
        if let onCloseInline {
            onCloseInline()
        } else {
            dismiss()
        }
    }

    // Separate sheet presentation from draft observers to keep SwiftUI
    // type checking tractable in Xcode 27, without changing behavior.
    private var editorWithDraftLifecycle: AnyView {
        AnyView(editorWithPresentation
            .onAppear {
                guard !draftActive else { return }
                restoreWorkoutDraft()
                if motionIncluded == nil {
                    motionIncluded = ATHLTHMotionWorkoutDefault.accountDefault(owner: session.profile.userID)
                }
                blocks = ATHLTHIntervalCardioExercise.bindingMissingReferences(
                    ATHLTHCardioRecipePolicy.normalized(blocks),
                    entries: exerciseLibrary.selectableExercises, includeOrdinaryRuns: true)
                if !draftRestored {
                    collapsedGroupIDs = []
                }
                if let focused = initialFocusedBlockIndex,
                   blocks.indices.contains(focused) {
                    // The Plan card uses the executable interval index, not
                    // just the compact group's first recipe item. Split only
                    // when a specific round was selected. This allows editing
                    // duration, pace, incline and recovery independently.
                    if let requestedStep = initialFocusedExecutionStepIndex,
                       let groupID = blocks[focused].groupID,
                       blocks[focused].groupKind == .intervals,
                       let individualized = ATHLTHIntervalGroupEditing.individualSteps(
                           in: blocks, groupID: groupID
                       ) {
                        blocks = individualized
                        let index = min(focused + requestedStep, blocks.count - 1)
                        expandedBlockIndex = index
                        selectedPhase = blocks[index].resolvedPhase
                    } else {
                        expandedBlockIndex = focused
                        selectedPhase = blocks[focused].resolvedPhase
                        if let groupID = blocks[focused].groupID {
                            collapsedGroupIDs.remove(groupID)
                        }
                    }
                }
                if usesDirectTrainTogetherSetup { synchronizeRunningEnvironment() }
                draftActive = true
                workbenchHistory.reset(to: workbenchRecipe)
                // Save the opened source immediately, including an imported
                // workout with no subsequent user edits before app suspension.
                // Never overwrite an existing snapshot until restore finishes.
                persistWorkoutDraft()
                if openFocusedStepEditor, let focused = expandedBlockIndex,
                   !resumeExercisePickerAfterWake, !resumeRunningPickerAfterWake,
                   resumeAuxiliarySheetAfterWake == nil {
                    // The parent opens this workout for one tapped plan row.
                    // Present its real step editor after the workout sheet has
                    // appeared, so the edit still uses the existing Save-to-Plan flow.
                    Task { @MainActor in
                        await Task.yield()
                        guard blocks.indices.contains(focused) else { return }
                        openStudioStepEditor(blockID: blocks[focused].editorDragID)
                    }
                }
                // Apply one explicitly requested block after the draft is
                // restored. Never insert it twice on sheet reappearance.
                if draftRestored {
                    // Return directly to the picker the athlete had open
                    // before app termination, not a step behind in Studio.
                    Task { @MainActor in
                        await Task.yield()
                        if resumeExercisePickerAfterWake {
                            showingExercisePicker = true
                            resumeExercisePickerAfterWake = false
                        } else if resumeRunningPickerAfterWake {
                            if offersCombinedCardio && !studioAdvanced {
                                combinedCardioPicker = true
                            }
                            showingRunningExercisePicker = true
                            resumeRunningPickerAfterWake = false
                        } else if resumeAuxiliarySheetAfterWake != nil {
                            resumeAuxiliarySheetIfNeeded()
                        }
                    }
                } else if !initialQuickAddConsumed, let initialQuickAdd {
                    initialQuickAddConsumed = true
                    if initialQuickAdd == "coach" {
                        Task { @MainActor in
                            await Task.yield()
                            guard draftActive else { return }
                            openWorkbenchCoach()
                        }
                    } else if initialQuickAdd == "exercise" {
                        // Present the shared library only after the Studio
                        // sheet has actually entered its view hierarchy.
                        Task { @MainActor in
                            await Task.yield()
                            guard draftActive else { return }
                            openExercisePicker()
                        }
                    } else {
                        applyInitialQuickAdd(initialQuickAdd)
                    }
                }
            }
            .onChange(of: blocks) { oldBlocks, newBlocks in
                // During a reorder only positions/phases change. Recompute
                // derived state once at release, not at every crossed row.
                guard !reorderInProgress else { return }
                // Deleting the last builder step must not silently recreate Free Run.
                if studioAdvanced, initialActivity == .running,
                   !oldBlocks.isEmpty, newBlocks.isEmpty,
                   !workbenchHistory.matchesCurrent(workbenchRecipe) {
                    studioBasicRunMode = .structured
                }
                let circuitDefaults = ATHLTHCircuitRoundRestPolicy.normalized(blocks)
                if circuitDefaults != blocks { blocks = circuitDefaults }
                if let selectedStepID = inlineStudioStepID, !blocks.contains(where: { $0.editorDragID == selectedStepID }) { inlineStudioStepID = nil }
                if let group = inlineStudioIntervalID, !blocks.contains(where: { $0.groupID == group }) { inlineStudioIntervalID = nil }
                if (initialActivity == .running || initialActivity == .walking || usesDirectTrainTogetherSetup) {
                    // New running/walking steps inherit the environment selected in
                    // Workout Details, including when added in Advanced.
                    synchronizeRunningEnvironment()
                }
                // A manual calendar time is the athlete's explicit choice.
                // Recalculate only derived estimates as recipe rows change;
                // otherwise importing a workout/exercise erased their input.
                if let manualDurationMinutes {
                    durationInputText = String(manualDurationMinutes)
                } else {
                    manualDurationMinutes = nil
                    durationInputText = knownDurationMinutes.map(String.init) ?? ""
                }
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: workbenchRecipe) { _, _ in
                guard draftActive, !draftFinished, !reorderInProgress else { return }
                workbenchHistory.record(workbenchRecipe)
            }
            .onChange(of: session.profile.userID) { _, _ in
                resetWorkbenchTransientState()
            }
            .onChange(of: session.signedIn) { _, _ in
                resetWorkbenchTransientState()
            }
            .onChange(of: title) { _, _ in
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: selectedRouteID) { oldValue, newValue in
                savedToMyWorkouts = false
                if let oldValue, newValue == nil {
                    // Deselecting navigation must never erase authored
                    // exercises, intervals, goals or an open Free Run.
                    // The old title-based removal also deleted steps with
                    // matching titles after their route had been cleared.
                    let withoutRoute = ATHLTHBasicWorkoutRoutePolicy
                        .clearingRoute(oldValue, in: blocks)
                    if withoutRoute != blocks {
                        blocks = withoutRoute
                        resequence()
                    }
                }
                if studioBasicGhostSelected, let route = activeRoute {
                    ghostDraft.enabled = true
                    ghostDraft.setTargetTimeText(
                        GhostTargetTimeFormatter.string(
                            TimeInterval(studioBasicGhostMinutes * 60)
                        ),
                        distanceKilometers: route.distanceKilometers
                    )
                }
                persistWorkoutDraft()
            }
            .onChange(of: selectedWorkoutGearIDs) { _, _ in
                if draftActive { gearSelectionTouched = true }
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: gearSelectionTouched) { _, _ in
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: selectedSpotifyPlaylist) { _, _ in
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: spotifyAutoplayOnStart) { _, _ in
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: spotifyIntervalTrack) { _, _ in
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: manualDurationMinutes) { _, _ in
                savedToMyWorkouts = false
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: pendingCopyDayIDs) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioVisiblePhases) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: selectedPhase) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioAdvanced) { _, _ in
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: studioBasicRunMode) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGoalSelected) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGhostSelected) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: intervalGhostConfiguration) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGoalKind) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGoalDistance) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGoalMinutes) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGoalPace) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGoalZone) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicGhostMinutes) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicWorkoutTitle) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicDate) { _, _ in scheduleWorkoutDraftCheckpoint() }
            .onChange(of: studioBasicRunEnvironment) { _, _ in
                if usesDirectTrainTogetherSetup { synchronizeRunningEnvironment() }
                scheduleWorkoutDraftCheckpoint()
            }
            .onChange(of: scenePhase) { _, phase in
                if studioFullscreenEditing {
                    // Presenting an iPad system card can temporarily make the
                    // scene inactive. That is not a background transition.
                    if phase == .background {
                        studioActuallyBackgrounded = true
                        resumeExercisePickerAfterWake = showingExercisePicker || resumeExercisePickerAfterWake
                        resumeRunningPickerAfterWake = showingRunningExercisePicker || resumeRunningPickerAfterWake
                        resumeAuxiliarySheetAfterWake = activeAuxiliarySheetKey ?? resumeAuxiliarySheetAfterWake
                        persistWorkoutDraft()
                    } else if phase == .active && studioActuallyBackgrounded {
                        studioActuallyBackgrounded = false
                        let exercise = resumeExercisePickerAfterWake
                        let running = resumeRunningPickerAfterWake
                        let auxiliary = resumeAuxiliarySheetAfterWake
                        resumeExercisePickerAfterWake = false
                        resumeRunningPickerAfterWake = false
                        resumeAuxiliarySheetAfterWake = nil
                        // Restore at most one missing child after actual
                        // backgrounding. Clear intent before presentation.
                        Task { @MainActor in
                            await Task.yield()
                            guard scenePhase == .active, draftActive, !draftFinished else { return }
                            let hasVisibleMenu = showingExercisePicker || showingRunningExercisePicker ||
                                activeAuxiliarySheetKey != nil || showingDiscardConfirmation
                            switch ATHLTHPlanModalTransitionPolicy.wakeRoute(
                                actuallyBackgrounded: true, hasVisibleMenu: hasVisibleMenu,
                                exercise: exercise, running: running, auxiliary: auxiliary
                            ) {
                            case .exercise: showingExercisePicker = true
                            case .running: showingRunningExercisePicker = true
                            case .auxiliary(let key):
                                resumeAuxiliarySheetAfterWake = key
                                resumeAuxiliarySheetIfNeeded()
                            case .none: break
                            }
                            persistWorkoutDraft()
                        }
                    }
                    return
                }
                if phase != .active {
                    // A suspended iOS sheet can be implicitly dismissed.
                    // Keep its presentation intent in the recoverable draft.
                    resumeExercisePickerAfterWake = showingExercisePicker
                        || resumeExercisePickerAfterWake
                    resumeRunningPickerAfterWake = showingRunningExercisePicker
                        || resumeRunningPickerAfterWake
                    resumeAuxiliarySheetAfterWake = activeAuxiliarySheetKey ??
                        resumeAuxiliarySheetAfterWake
                    persistWorkoutDraft()
                } else if resumeExercisePickerAfterWake ||
                            resumeRunningPickerAfterWake ||
                            resumeAuxiliarySheetAfterWake != nil {
                    Task { @MainActor in
                        await Task.yield()
                        if resumeExercisePickerAfterWake && !showingExercisePicker {
                            showingExercisePicker = true
                        }
                        if resumeRunningPickerAfterWake && !showingRunningExercisePicker {
                            showingRunningExercisePicker = true
                        }
                        resumeExercisePickerAfterWake = false
                        resumeRunningPickerAfterWake = false
                        if resumeAuxiliarySheetAfterWake != nil {
                            // Never replace an already-visible child card.
                            // When the scene was merely backgrounded, its
                            // SwiftUI presentation and scroll position live
                            // on unchanged. Only restore a genuinely missing
                            // child sheet after iOS removed the original.
                            if activeAuxiliarySheetKey == nil {
                                await Task.yield()
                                resumeAuxiliarySheetIfNeeded()
                            } else {
                                // The same (or a newer) sheet is still open.
                                // A stale wake marker must not navigate back.
                                resumeAuxiliarySheetAfterWake = nil
                            }
                        }
                        persistWorkoutDraft()
                    }
                }
            }
            .onChange(of: externalCloseRequest) { _, _ in
                if draftContext.hasPrefix("coach-proposal-") {
                    closeCoachProposalEditor()
                } else {
                    showingDiscardConfirmation = true
                }
            }
            .onDisappear { persistWorkoutDraft() }
            .onChange(of: showingExercisePicker) { _, showing in
                exercisesAddedInPicker = 0
                if !showing {
                    exerciseTargetGroupID = nil
                    pendingNewGroupKind = nil
                    configuringStrengthFormat = false
                    // An intentional close releases the saved picker flag.
                    if scenePhase == .active && !resumeExercisePickerAfterWake {
                        persistWorkoutDraft()
                    }
                } else {
                    persistWorkoutDraft()
                }
            }
            .onChange(of: showingRunningExercisePicker) { _, _ in
                persistWorkoutDraft()
            }
            // One observer avoids another nine nested SwiftUI modifier
            // types in this already large editor's view graph.
            .onChange(of: activeAuxiliarySheetKey) { _, _ in
                persistWorkoutDraft()
            }
            .task {
                if exerciseLibrary.allExercises.isEmpty {
                    await exerciseLibrary.refresh()
                }
            })
    }

    // One shared iPhone/iPad editor: only the presentation adapts.
    // All block operations, validation, draft recovery and save closures
    // remain in WorkoutTemplateBuilderView on both platforms.
    private var studioPlanHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHPlannedWorkoutStudioHeader(
                workoutName: $title,
                activity: initialActivity,
                blocks: blocks,
                durationMinutes: resolvedDurationMinutes,
                route: activeRoute,
                scheduledAt: plannedDate != nil ? $studioBasicDate : nil,
                dateSelectionLocked: focusedPlannerDay != nil,
                scheduleReadOnly: onSaveSharedRevision != nil,
                compactScheduleEditing: usesDirectTrainTogetherSetup,
                simpleMetrics: !studioAdvanced,
                runningEnvironment: Binding(get: { studioBasicRunEnvironment }, set: { chooseWorkoutEnvironment($0) }),
                sharedTrainingEnvironment: usesDirectTrainTogetherSetup ? studioBasicRunEnvironment : nil,
                trainingPartnerName: collaborationPartnerName,
                trainingPartnerID: collaborationPartnerID ?? requiredInitialFriendID,
                trainingPartnerProfile: collaborationPartnerProfile,
                collaborationInviteSent: collaborationInviteSent,
                collaborationInviteSending: collaborationInviteSending,
                onInviteToBuild: nil
            )
            if let collaborationRules {
                collaborationRules
            }
            // Audio Coach, Spotify and advanced options are grouped
            // underneath the workout instead of above its hero card.
        }
    }

    // The editor previously passed the full nested ViewThatFits / planned
    // workout tree into the enclosing ScrollView's generic type. On iPad
    // (build 130) that made Swift type metadata resolution recurse until the
    // main thread hit its stack guard while presenting a step editor.
    // Erase the workbench boundary, not the workout state or bindings.
    // Detailed builder is a subpage of the same draft, without identity card.
    private var studioPlanWorkspace: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 8) {
            workbenchHistoryBar
            plannedStudio
        })
    }

    private func openWorkoutBuilder() {
        guard !quickStartBusy, !collaborationInviteSending else { return }
        studioAdvanced = true
        collapsedGroupIDs.removeAll()
        persistWorkoutDraft()
    }

    private func finishWorkoutBuilder() {
        // No save, launch, copy or reconstruction of the recipe.
        inlineStudioStepID = nil
        inlineStudioIntervalID = nil
        studioAdvanced = false
        persistWorkoutDraft()
    }

    private var workoutBuilderToolbarButton: some View {
        Button {
            if studioAdvanced { finishWorkoutBuilder() }
            else { openWorkoutBuilder() }
        } label: {
            Text(studioAdvanced ? tr("Done", "Ferdig") : tr("Builder", "Øktbygger"))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.leading, studioAdvanced ? 14 : 0)
                .padding(.trailing, 14)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(studioAccent)
        .accessibilityIdentifier(studioAdvanced ? "athlth-workout-builder-done" : "athlth-workout-builder-open")
        .disabled(quickStartBusy || collaborationInviteSending)
    }

    // Isolate the heavyweight ScrollView content from the many sheet and
    // onChange modifiers. Avoid a single extremely deep SwiftUI generic type.
    private var studioPanelCount: Int {
        ATHLTHWorkoutStudioLayoutPolicy.panelCount(
            isIPad: ATHLTHDeviceRole.isIPad, planned: true,
            advanced: studioAdvanced, width: studioEditorWidth,
            accessibility: studioDynamicType.isAccessibilitySize,
            inspectorRequested: inlineStudioStepID != nil
        )
    }

    private var canOpenInlineStepInspector: Bool {
        ATHLTHWorkoutStudioLayoutPolicy.panelCount(
            isIPad: ATHLTHDeviceRole.isIPad, planned: true,
            advanced: studioAdvanced, width: studioEditorWidth,
            accessibility: studioDynamicType.isAccessibilitySize,
            inspectorRequested: true
        ) == 3
    }

    private var editorScrollContent: AnyView {
        // Keep geometry and inspector observers confined to the iPad layout.
        // Recipe history belongs to the shared editor lifecycle.
        guard ATHLTHDeviceRole.isIPad else { return singleColumnEditorContent }
        return AnyView(
            Group {
                if studioPanelCount > 1 {
                    iPadWorkoutWorkbench
                } else {
                    singleColumnEditorContent
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                studioEditorWidth = width
            }
            .onChange(of: studioPanelCount) { old, new in
                if old == 3 && new != 3 {
                    if let selectedStepID = inlineStudioStepID,
                       blocks.contains(where: { $0.editorDragID == selectedStepID }) {
                        inlineStudioStepID = nil
                        inlineStudioIntervalID = nil
                        if studioStepEditorSelection == nil {
                            openStudioStepEditor(blockID: selectedStepID)
                        }
                    } else {
                        inlineStudioStepID = nil
                        inlineStudioIntervalID = nil
                    }
                }
            }
        )
    }

    private var iPadWorkoutWorkbench: AnyView {
        AnyView(
            GeometryReader { geometry in
                let widths = ATHLTHWorkoutStudioLayoutPolicy.widths(
                    total: geometry.size.width - 24,
                    summaryFraction: studioSummaryFraction,
                    inspectorFraction: studioInspectorFraction,
                    advanced: studioPanelCount == 3
                )
                HStack(alignment: .top, spacing: 8) {
                    workbenchPanel {
                        if !studioAdvanced {
                            studioPlanHeader
                        }
                        if studioAdvanced {
                            workbenchPhaseOverview
                            if acceptsLibraryExerciseDrops {
                                ATHLTHStudioDragExerciseLibrary(vertical: true) { id in
                                    _ = insertStudioLibraryExercise(id, phase: selectedPhase, before: nil)
                                }
                            }
                            // Builder focuses on phases, library and step inspector.
                        }
                        if let actionNotice {
                            Label(actionNotice, systemImage: "info.circle")
                                .font(.subheadline)
                                .foregroundStyle(studioInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("athlth-ipad-workbench-notice")
                        }
                        if draftNotice {
                            Label(tr("Recovered saved draft", "Gjenopprettet lagret utkast"), systemImage: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(studioAccent)
                        }
                    }
                    .frame(width: widths.summary)
                    workbenchResizeHandle(fraction: $studioSummaryFraction, total: geometry.size.width, reversed: false)
                    workbenchPanel {
                        if studioAdvanced {
                            if !studioFullscreenEditing {
                                workbenchHistoryBar
                            }
                            plannedStudio
                            builderTrainingPlace
                        } else {
                            simplePlannedWorkoutComposer
                            activeWorkoutExtrasSection
                            workoutGearSection
                        }
                    }
                    .frame(maxWidth: .infinity)
                    if studioPanelCount == 3 {
                        workbenchResizeHandle(fraction: $studioInspectorFraction, total: geometry.size.width, reversed: true)
                        workbenchPanel {
                            workbenchInspector
                        }
                        .frame(width: widths.inspector)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(studioBackground)
            .accessibilityIdentifier("athlth-ipad-workout-workbench")
        )
    }

    private func workbenchPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ATHLTHTheme.planGoldRule.opacity(0.6), lineWidth: 0.8).allowsHitTesting(false) }
    }

    private func workbenchResizeHandle(fraction: Binding<Double>, total: CGFloat, reversed: Bool) -> some View {
        Rectangle().fill(.clear)
            .frame(width: 10)
            .overlay { Capsule().fill(ATHLTHTheme.planGoldRule).frame(width: 3, height: 44) }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onEnded { value in
                let delta = Double(value.translation.width / max(total, 1)) * (reversed ? -1 : 1)
                fraction.wrappedValue = min(0.39, max(0.23, fraction.wrappedValue + delta))
            })
            .accessibilityLabel(tr("Resize panel", "Endre panelbredde"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: fraction.wrappedValue = min(0.39, fraction.wrappedValue + 0.02)
                case .decrement: fraction.wrappedValue = max(0.23, fraction.wrappedValue - 0.02)
                @unknown default: break
                }
            }
    }

    private func resetWorkbenchTransientState() {
        showingWorkbenchCoach = false
        workbenchCoachOwner = nil
        workbenchCoachRecoveryRequest = nil
        workbenchCoachDrafts = []
        workbenchCoachMenu = nil
        workbenchCoachNotice = nil
        inlineStudioStepID = nil
        inlineStudioIntervalID = nil
        workbenchHistory = ATHLTHWorkoutWorkbenchHistory()
    }

    private var workbenchRecipe: ATHLTHWorkoutWorkbenchHistory.Recipe {
        .init(blocks: blocks, phases: studioVisiblePhases, routeID: selectedRouteID,
              ownedBlockIDs: studioBasicOwnedBlockIDs.intersection(Set(blocks.map(\.editorDragID))),
              runMode: studioBasicRunMode)
    }

    private func setReorderActivity(_ active: Bool) {
        guard active != reorderInProgress else { return }
        if active {
            workbenchHistory.record(workbenchRecipe)
            pendingDraftCheckpoint?.cancel()
            pendingDraftCheckpoint = nil
            reorderInProgress = true
        } else {
            reorderInProgress = false
            workbenchHistory.record(workbenchRecipe)
            savedToMyWorkouts = false
            if manualDurationMinutes == nil {
                durationInputText = knownDurationMinutes.map(String.init) ?? ""
            }
            scheduleWorkoutDraftCheckpoint()
        }
    }

    @ViewBuilder
    private var workbenchHistoryBar: some View {
        if workbenchHistory.hasAvailableAction {
            HStack(spacing: 0) {
                Button {
                    // Flush the latest edit even if SwiftUI has not yet delivered
                    // the onChange callback (e.g. a fast tap after editing).
                    workbenchHistory.record(workbenchRecipe)
                    if let recipe = workbenchHistory.undo() { restoreWorkbenchRecipe(recipe) }
                } label: {
                    Label(tr("Undo", "Angre"), systemImage: "arrow.uturn.backward")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 13, weight: .medium)).frame(width: 44, height: 44)
                }
                .disabled(reorderInProgress || !workbenchHistory.canUndo)
                .accessibilityIdentifier("athlth-ipad-workbench-undo")
                Button {
                    workbenchHistory.record(workbenchRecipe)
                    if let recipe = workbenchHistory.redo() { restoreWorkbenchRecipe(recipe) }
                } label: {
                    Label(tr("Redo", "Gjør om"), systemImage: "arrow.uturn.forward")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 13, weight: .medium)).frame(width: 44, height: 44)
                }
                .disabled(reorderInProgress || !workbenchHistory.canRedo)
                .accessibilityIdentifier("athlth-ipad-workbench-redo")
            }
            .buttonStyle(.borderless)
            .tint(studioAccent)
        }
    }

    private func restoreWorkbenchRecipe(_ recipe: ATHLTHWorkoutWorkbenchHistory.Recipe) {
        // Route changes reset history rather than rewinding route/ghost settings.
        guard recipe.routeID == selectedRouteID else {
            workbenchHistory.reset(to: workbenchRecipe)
            return
        }
        inlineStudioStepID = nil
        inlineStudioIntervalID = nil
        blocks = recipe.blocks
        studioVisiblePhases = recipe.phases
        studioBasicOwnedBlockIDs = recipe.ownedBlockIDs.intersection(Set(blocks.map(\.editorDragID)))
        if let runMode = recipe.runMode { studioBasicRunMode = runMode }
        expandedBlockIndex = nil
        expandedBasicFormats.formIntersection(Set(blocks.compactMap(\.groupID)))
        if !studioVisiblePhases.contains(selectedPhase) {
            selectedPhase = blocks.first?.resolvedPhase ?? .main
        }
        persistWorkoutDraft()
    }

    private var workbenchCoachFocuses: [ATHLTHCoachChatWorkoutIntake.Focus] {
        switch initialActivity {
        case .running: return [.running]
        case .walking: return [.walking]
        case .strength: return ATHLTHCoachChatWorkoutIntake.Focus.allCases.filter { $0 != .running && $0 != .walking }
        default: return ATHLTHCoachChatWorkoutIntake.Focus.allCases
        }
    }

    private func workbenchCoachPlaceAllowed(_ place: ATHLTHCoachChatPlanIntake.Place, combined: Bool) -> Bool {
        // The selected place applies only to newly generated blocks.
        return ATHLTHPlannedWorkoutMetrics.coachPlaceAllowed(
            place, combined: combined, shared: usesDirectTrainTogetherSetup,
            hasRoute: false, hasTreadmill: false)
    }

    private var workbenchCoachSelectedEnvironment: RunEnvironment {
        ATHLTHPlannedWorkoutMetrics.coachEnvironment(
            place: workbenchCoachIntake.place, current: studioBasicRunEnvironment)
    }

    private func openWorkbenchCoach(improving: Bool = false) {
        guard session.signedIn else {
            actionNotice = tr("Sign in to use Coach.", "Logg inn for å bruke Coach.")
            return
        }
        workbenchCoachImproving = improving && !blocks.isEmpty
        workbenchCoachOriginal = blocks
        workbenchCoachSupplementPhase = .main
        workbenchCoachReplacement = nil
        workbenchCoachPlaceTouched = false
        workbenchCoachRunShare = 50
        var intake = ATHLTHCoachChatWorkoutIntake()
        if !editorDestination.isShared {
            let preferences = ATHLTHTrainingProfile.load(userID: session.profile.userID).coachPreferences
            intake.experience = preferences?.experience ?? .beginner
            if let place = preferences?.place, place != .seasonal {
                intake.place = place
                workbenchCoachPlaceTouched = true
            }
            intake.strengthGoal = preferences?.strengthGoal
        }
        if initialActivity == .running { intake.focus = .running }
        if initialActivity == .walking { intake.focus = .walking }
        if initialActivity == .running || initialActivity == .walking || usesDirectTrainTogetherSetup {
            intake.place = studioBasicRunEnvironment == .outdoor ? .outdoors : .gym
        }
        if !workbenchCoachPlaceAllowed(intake.place, combined: false) {
            intake.place = workbenchCoachPlaceAllowed(.gym, combined: false) ? .gym : .outdoors
        }
        if workbenchCoachImproving {
            // Start from the actual workout, while allowing the athlete to
            // choose a different training type or complementary muscle groups.
            let strengthEntries = blocks.compactMap {
                ATHLTHExerciseReferenceResolver.resolve($0, in: exerciseLibrary.selectableExercises)
            }
            if workbenchCoachFocuses.contains(.fullBody),
               blocks.contains(where: { StudioTimeBudget.ordinaryStrength($0) }) {
                intake.focus = .fullBody
                // A focused day (three or more exercises of one kind) stays
                // focused. Otherwise Coach fills in what the workout lacks.
                let focusedDay = strengthEntries.count >= 3 &&
                    Set(strengthEntries.map { ATHLTHUniversalCoachPolicy.movementPattern($0) }).count == 1
                let groups = ATHLTHCoachChatWorkoutIntake.MuscleGroup.allCases.filter { group in
                    focusedDay && strengthEntries.contains { group.matches($0) }
                }
                intake.muscleGroups = groups.isEmpty ? nil : Set(groups.prefix(4))
            } else if workbenchCoachFocuses.contains(.running),
                      blocks.contains(where: { $0.kind == .run && $0.cardioActivity != .walking }) {
                intake.focus = .running
            } else if workbenchCoachFocuses.contains(.walking),
                      blocks.contains(where: { $0.kind == .run }) {
                intake.focus = .walking
            }
            if usesDirectTrainTogetherSetup {
                intake.place = studioBasicRunEnvironment == .outdoor ? .outdoors : .gym
            }
        }
        if !workbenchCoachPlaceTouched {
            if intake.isStrengthFocus { intake.place = .gym }
            else if intake.focus == .running || intake.focus == .walking {
                intake.place = studioBasicRunEnvironment == .treadmill ? .gym : .outdoors
            }
        }
        let requested = workbenchCoachImproving ? 20 : ((resolvedDurationMinutes ?? 30) + 2) / 5 * 5
        intake.minutes = min(intake.durationRange.upperBound, max(intake.durationRange.lowerBound, requested))
        if editorDestination.isShared {
            intake.forTogether = true
            intake.ownOnly = false
        }
        workbenchCoachRecoveryRequest = nil
        workbenchCoachIntake = intake
        workbenchCoachMenu = nil
        workbenchCoachDrafts = []
        workbenchCoachNotice = nil
        workbenchCoachOwner = session.profile.userID
        showingWorkbenchCoach = true
    }

    private func generateWorkbenchSuggestions(healthWorkouts: [WorkoutSummary]) {
        guard session.signedIn, session.profile.userID == workbenchCoachOwner else { return }
        var intake = workbenchCoachIntake
        guard workbenchCoachPlaceAllowed(intake.place, combined: workbenchCoachCombined) else {
            workbenchCoachNotice = tr("The selected location conflicts with an existing route or treadmill step.",
                                      "Treningsstedet passer ikke med en eksisterende rute eller tredemølleøvelse.")
            return
        }
        let selectedEnvironment = workbenchCoachSelectedEnvironment
        intake.alternatives = 1
        intake.ownOnly = false
        intake.requiredExerciseNames = intake.requiredExerciseNames?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        intake.excludedExerciseNames = intake.excludedExerciseNames?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if editorDestination.isShared {
            intake.forTogether = true
            intake.ownOnly = false
            if intake.method == .emom || intake.method == .amrap { intake.method = .traditional }
        }
        let historyAllowed = !editorDestination.isShared && CoachHistoryPermission.isEnabled(userID: session.profile.userID)
        let evidence = historyAllowed
            ? ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: healthWorkouts) : [:]
        let owner = session.profile.userID
        let originalIntake = workbenchCoachIntake
        let original = workbenchCoachOriginal
        let improving = workbenchCoachImproving
        let supplementPhase = workbenchCoachSupplementPhase
        let existingIDs = improving ? Set(original.compactMap(\.exerciseID)) : []
        let library = exerciseLibrary.selectableExercises
        let duplicateIDs = improving ? Set(library.filter { entry in
            original.contains { block in
                block.kind == .exercise &&
                ATHLTHExerciseReferenceResolver.key(block.title) == ATHLTHExerciseReferenceResolver.key(entry.exercise.name)
            }
        }.map(\.id)) : []
        let history = historyAllowed ? (ATHLTHWorkoutRecordingArbiter.strength?.workoutHistory ?? []) : []
        let token = UUID()
        workbenchCoachRecoveryRequest = token
        Task { @MainActor in
            defer {
                if workbenchCoachRecoveryRequest == token { workbenchCoachRecoveryRequest = nil }
            }
            var recovery: [RecoveryAIMuscleInput] = []
            if historyAllowed && intake.forTogether != true &&
                (plannedDate.map { Calendar.current.isDateInToday($0) } ?? true) {
                recovery = await ATHLTHCoachMuscleRecoveryContext.snapshot(
                    userID: owner, history: history, workouts: healthWorkouts)
            }
            guard !Task.isCancelled, showingWorkbenchCoach, session.signedIn,
                  session.profile.userID == owner, workbenchCoachOwner == owner,
                  workbenchCoachRecoveryRequest == token, workbenchCoachIntake == originalIntake,
                  workbenchCoachSupplementPhase == supplementPhase,
                  blocks == original, blocks.map(\.editorDragID) == original.map(\.editorDragID) else { return }
            let stillAllowed = historyAllowed && CoachHistoryPermission.isEnabled(userID: owner)
            let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(
                intake, library: exerciseLibrary.selectableExercises,
                history: stillAllowed ? history : [],
                aerobicEvidence: stillAllowed ? evidence : [:],
                excludedExerciseIDs: (editorDestination.isShared ? Set<UUID>() : ATHLTHCoachPreferences.excludedIDs(for: owner))
                    .union(existingIDs).union(duplicateIDs),
                recoveryMuscles: stillAllowed ? recovery : [],
                complementing: improving ? original : []
            )
            // Keep the selected location in the preview. Do not change the
            // shared draft itself until the athlete accepts this proposal.
            workbenchCoachDrafts = drafts.compactMap { draft in
                var workout = draft.workout
                workout.workoutBlocks = workout.resolvedWorkoutBlocks.map { block in
                    guard block.kind == .run || block.kind == .exercise else { return block }
                    if usesDirectTrainTogetherSetup {
                        if block.kind == .run && selectedEnvironment == .treadmill {
                            return ATHLTHWorkoutRunEnvironmentSync.applying(.treadmill, to: block)
                        }
                        return ATHLTHPlannedRunStepEditor.applyingIndoor(selectedEnvironment != .outdoor, to: block)
                    }
                    if block.kind == .run && intake.treadmillMinutes == nil &&
                        intake.place == .gym && studioBasicRunEnvironment == .treadmill {
                        return ATHLTHWorkoutRunEnvironmentSync.applying(.treadmill, to: block)
                    }
                    return ATHLTHPlannedRunStepEditor.applyingIndoor(intake.place != .outdoors, to: block)
                }
                if improving {
                    let additions = ATHLTHPlannedWorkoutMetrics.coachSupplement(
                        existing: original, proposed: workout.resolvedWorkoutBlocks, phase: supplementPhase)
                    guard !additions.isEmpty else { return nil }
                    let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: additions)
                    guard let seconds, seconds <= Double(intake.minutes * 60) else { return nil }
                    workout.workoutBlocks = additions
                    workout.durationMinutes = Int(ceil(seconds / 60))
                    workout.routeID = nil
                    workout.title = tr("Suggested additions", "Foreslåtte tillegg")
                }
                if usesDirectTrainTogetherSetup {
                    workout.trainTogetherIndoor = selectedEnvironment != .outdoor
                }
                return ATHLTHCoachChatWorkoutDraft(id: draft.id, workout: workout, date: draft.date,
                    used: draft.used, forTogether: draft.forTogether, requestedMinutes: draft.requestedMinutes,
                    requestedRunMinutes: draft.requestedRunMinutes)
            }
            if workbenchCoachDrafts.isEmpty {
                if improving {
                    workbenchCoachNotice = tr("No new suitable movements for these choices. Try other muscle groups, a different phase or more time.",
                                              "Fant ingen nye passende øvelser med disse valgene. Prøv andre muskelgrupper, en annen del av økten eller mer tid.")
                } else if intake.isStrengthFocus && intake.place != .gym &&
                    workbenchCoachPlaceAllowed(.gym, combined: false) {
                    workbenchCoachNotice = tr("No suitable workout for these muscles and the available equipment. Try the gym or choose more muscle groups.",
                                              "Fant ingen passende økt for muskelgruppene med tilgjengelig utstyr. Prøv treningssenter eller velg flere muskelgrupper.")
                } else {
                    workbenchCoachNotice = tr("No suitable workout for these choices. Try a different training method, muscle group or exercise preferences.",
                                              "Fant ingen passende økt med disse valgene. Prøv en annen treningsmetode, muskelgruppe eller juster øvelsesønskene.")
                }
            } else {
                workbenchCoachNotice = nil
            }
        }
    }

    private enum WorkbenchCoachMenu: String, Identifiable {
        case muscles, format, endurance, recovery, duration, place, additional
        var id: String { rawValue }
    }

    private var workbenchCoachCanCombine: Bool {
        !workbenchCoachImproving && !editorDestination.isShared && workbenchCoachFocuses.contains(.running)
            && workbenchCoachFocuses.contains(.fullBody)
    }

    private var workbenchCoachCombined: Bool { workbenchCoachIntake.treadmillMinutes != nil }

    private var workbenchCoachMethods: [ATHLTHCoachChatWorkoutIntake.Method] {
        if workbenchCoachCombined || workbenchCoachIntake.focus != .fullBody ||
            !workbenchCoachIntake.activeMuscleGroups.isEmpty { return [.traditional] }
        return ATHLTHCoachChatWorkoutIntake.Method.allCases.filter {
            !editorDestination.isShared || ($0 != .emom && $0 != .amrap)
        }
    }

    private func workbenchCoachChoose(_ focus: ATHLTHCoachChatWorkoutIntake.Focus, combined: Bool = false) {
        guard workbenchCoachFocuses.contains(focus), !combined || workbenchCoachCanCombine else { return }
        var next = workbenchCoachIntake
        if next.focus != focus {
            next.focus = focus
            next.muscleGroups = nil
            next.regionalFocus = nil
            next.method = .traditional
            next.enduranceGoal = nil
            next.recoveryGoal = nil
            next.requiredExerciseNames = nil
            next.excludedExerciseNames = nil
        }
        next.treadmillMinutes = nil
        if !workbenchCoachPlaceTouched && next.focus != workbenchCoachIntake.focus {
            if next.isStrengthFocus { next.place = .gym }
            else if next.focus == .running || next.focus == .walking { next.place = .outdoors }
        }
        if combined {
            next.place = .gym
            next.minutes = max(20, next.minutes)
            next.treadmillMinutes = ATHLTHCoachWorkoutMix.runMinutes(share: workbenchCoachRunShare, total: next.minutes)
            next.method = .traditional
        }
        if !workbenchCoachPlaceAllowed(next.place, combined: combined) {
            next.place = workbenchCoachPlaceAllowed(.gym, combined: combined) ? .gym : .outdoors
        }
        next.minutes = min(next.durationRange.upperBound, max(next.durationRange.lowerBound, next.minutes))
        workbenchCoachIntake = next
    }

    /// Strength and running can both be on. Everything else is chosen alone.
    private func workbenchCoachTap(_ part: ATHLTHCoachWorkoutMix.Part) {
        guard workbenchCoachCanCombine else {
            workbenchCoachChoose(part == .strength ? .fullBody : .running)
            return
        }
        let current = ATHLTHCoachWorkoutMix.Selection(
            strength: workbenchCoachIntake.isStrengthFocus,
            running: workbenchCoachCombined || workbenchCoachIntake.focus == .running)
        let next = ATHLTHCoachWorkoutMix.tapped(part, in: current)
        guard next != current else { return }
        if next.strength {
            workbenchCoachChoose(.fullBody, combined: next.running)
        } else {
            workbenchCoachChoose(.running)
        }
    }

    private var workbenchCoachMix: some View {
        ATHLTHCoachWorkoutMixCard(
            total: workbenchCoachIntake.minutes,
            runShare: ATHLTHCoachWorkoutMix.fitted(workbenchCoachRunShare, total: workbenchCoachIntake.minutes),
            ink: studioInk, accent: studioAccent
        ) { share in
            let fitted = ATHLTHCoachWorkoutMix.fitted(share, total: workbenchCoachIntake.minutes)
            guard fitted != workbenchCoachRunShare else { return }
            workbenchCoachRunShare = fitted
            workbenchCoachIntake.treadmillMinutes = ATHLTHCoachWorkoutMix.runMinutes(
                share: fitted, total: workbenchCoachIntake.minutes)
        }
    }

    private var workbenchCoachSummary: String {
        let activity: String
        if workbenchCoachCombined { activity = tr("Strength and running", "Styrke og løping") }
        else if workbenchCoachIntake.isStrengthFocus { activity = tr("Strength", "Styrke") }
        else if workbenchCoachIntake.focus == .running { activity = tr("Running", "Løping") }
        else if workbenchCoachIntake.focus == .walking { activity = tr("Walking", "Gåtur") }
        else { activity = tr("Recovery", "Restitusjon") }
        return [activity, "\(workbenchCoachIntake.minutes) min", workbenchCoachIntake.place.title].joined(separator: " · ")
    }

    private var workbenchCoachArtwork: String {
        if workbenchCoachCombined { return "TreadmillRecentCardHero" }
        if workbenchCoachIntake.isStrengthFocus { return "StrengthQuickHero" }
        if workbenchCoachIntake.focus == .running { return "GoalRunning" }
        return workbenchCoachIntake.focus == .walking ? "TrainHero" : "RecoveryHero"
    }

    private func workbenchCoachTile(_ title: String, symbol: String, selected: Bool,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: symbol).font(.title2.weight(.medium)).frame(minHeight: 30)
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .opacity(selected ? 1 : 0.28)
                        .accessibilityHidden(true)
                }
                Text(title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .foregroundStyle(selected ? Color.white : studioInk)
            .background(selected ? studioAccent : ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func workbenchCoachRow(_ title: String, value: String, symbol: String,
                                   menu: WorkbenchCoachMenu) -> some View {
        Button { workbenchCoachMenu = menu } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.body.weight(.medium))
                    .foregroundStyle(studioAccent).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(studioInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func workbenchCoachGroup<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(studioInk).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { rows() }
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var workbenchCoachRowDivider: some View { Divider().padding(.leading, 54) }

    private var workbenchCoachEnduranceChoices: [ATHLTHUniversalCoachPolicy.EndurancePreference] {
        ATHLTHUniversalCoachPolicy.EndurancePreference.choices(
            running: workbenchCoachIntake.focus == .running,
            outdoors: workbenchCoachIntake.place == .outdoors)
    }

    private var workbenchCoachRecoveryChoices: [(String, String)] {
        [("automatic", tr("Varied recovery", "Variert restitusjon")),
         ("calm", tr("Breathing and calm", "Pust og avspenning")),
         ("mobility", tr("Mobility", "Mobilitet")),
         ("post-run", tr("After running", "Etter løping")),
         ("post-legs", tr("After leg day", "Etter beintrening")),
         ("upper", tr("Upper body", "Overkropp")),
         ("massage", tr("Self-massage", "Egenmassasje"))]
    }

    private var workbenchCoachTiles: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: studioDynamicType.isAccessibilitySize ? 220 : 135), spacing: 10)], spacing: 10) {
            if workbenchCoachFocuses.contains(.fullBody) {
                workbenchCoachTile(tr("Strength", "Styrke"), symbol: "dumbbell",
                    selected: workbenchCoachIntake.isStrengthFocus) { workbenchCoachTap(.strength) }
            }
            if workbenchCoachFocuses.contains(.running) {
                workbenchCoachTile(tr("Running", "Løping"), symbol: "figure.run",
                    selected: workbenchCoachCombined || workbenchCoachIntake.focus == .running) { workbenchCoachTap(.running) }
            }
            if workbenchCoachFocuses.contains(.walking) {
                workbenchCoachTile(tr("Walking", "Gå"), symbol: "figure.walk",
                    selected: workbenchCoachIntake.focus == .walking) { workbenchCoachChoose(.walking) }
            }
            if workbenchCoachFocuses.contains(.recovery) {
                workbenchCoachTile(tr("Recovery", "Restitusjon"), symbol: "heart.text.square",
                    selected: workbenchCoachIntake.focus == .recovery) { workbenchCoachChoose(.recovery) }
            }
        }
    }

    private var workbenchCoachSetup: some View {
        VStack(alignment: .leading, spacing: 22) {
            if workbenchCoachImproving {
                VStack(alignment: .leading, spacing: 6) {
                    Label("ATHLTH COACH", systemImage: "sparkles")
                        .font(.caption.weight(.semibold)).tracking(1.4).foregroundStyle(studioAccent)
                    Text(tr("Complete your workout.", "Bygg videre på økten."))
                        .font(.system(.largeTitle, design: .serif).weight(.semibold)).foregroundStyle(studioInk)
                        .accessibilityAddTraits(.isHeader)
                    Text(tr("Choose what to add. Your existing exercises stay unchanged.", "Velg hva du vil supplere med. Øvelsene du har valgt beholdes uendret."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                ATHLTHCoachWorkoutCover(title: tr("Your next workout.", "Din neste økt."),
                    summary: workbenchCoachSummary, artwork: workbenchCoachArtwork)
            }

            if workbenchCoachImproving {
                VStack(alignment: .leading, spacing: 10) {
                    Label(tr("Your current workout", "Økten din nå"), systemImage: "checkmark.circle")
                        .font(.headline).foregroundStyle(studioInk)
                    ATHLTHWorkoutCompactOutlineView(
                        blocks: workbenchCoachOriginal,
                        isRunning: resolvedWorkoutKind == .running,
                        showsExerciseArtwork: true, opensLibraryExerciseDetails: true,
                        showsPhaseLabels: true, showsCoachWeightSuggestions: false)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
                Text(tr("Where to add", "Hvilken del vil du supplere?")).font(.headline).foregroundStyle(studioInk)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: studioDynamicType.isAccessibilitySize ? 220 : 135), spacing: 10)], spacing: 10) {
                    ForEach([WorkoutPhaseKind.warmup, .main, .cooldown]) { phase in
                        workbenchCoachTile(phase.title, symbol: phase.symbol,
                            selected: workbenchCoachSupplementPhase == phase) {
                            workbenchCoachSupplementPhase = phase
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(workbenchCoachImproving ? tr("What to add", "Hva vil du legge til?") : tr("Training type", "Treningsform"))
                        .font(.headline).foregroundStyle(studioInk).accessibilityAddTraits(.isHeader)
                    if workbenchCoachCanCombine {
                        Text(tr("Strength and running can be combined.", "Styrke og løping kan velges sammen."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                workbenchCoachTiles
                if workbenchCoachCombined { workbenchCoachMix }
            }

            if workbenchCoachIntake.isStrengthFocus {
                workbenchCoachGroup(tr("Strength", "Styrke")) {
                    workbenchCoachRow(tr("Muscle groups", "Muskelgrupper"), value: workbenchCoachIntake.workoutFocusTitle,
                        symbol: "figure.strengthtraining.traditional", menu: .muscles)
                    workbenchCoachRowDivider
                    workbenchCoachRow(tr("Training method", "Treningsmetode"), value: (workbenchCoachIntake.method ?? .traditional).title,
                        symbol: "square.stack.3d.up", menu: .format)
                }
            } else if workbenchCoachIntake.focus == .recovery {
                workbenchCoachGroup(tr("Recovery", "Restitusjon")) {
                    workbenchCoachRow(tr("Recovery type", "Restitusjonsform"),
                        value: workbenchCoachRecoveryChoices.first { $0.0 == workbenchCoachIntake.recoveryGoal }?.1 ?? workbenchCoachRecoveryChoices[0].1,
                        symbol: "heart.text.square", menu: .recovery)
                }
            } else {
                workbenchCoachGroup(workbenchCoachIntake.focus == .walking ? tr("Walking", "Gåtur") : tr("Running", "Løping")) {
                    workbenchCoachRow(tr("Training method", "Treningsmetode"),
                        value: workbenchCoachEnduranceChoices.first { $0.rawValue == workbenchCoachIntake.enduranceGoal }?.title ?? tr("Let Coach choose", "La Coach velge"),
                        symbol: workbenchCoachIntake.focus == .walking ? "figure.walk" : "figure.run", menu: .endurance)
                }
            }

            workbenchCoachGroup(tr("Time & place", "Tid og sted")) {
                workbenchCoachRow(workbenchCoachImproving ? tr("Extra time", "Tid til tillegg") : tr("Duration", "Treningslengde"),
                    value: "\(workbenchCoachIntake.minutes) min", symbol: "clock", menu: .duration)
                workbenchCoachRowDivider
                workbenchCoachRow(tr("Location", "Treningssted"), value: workbenchCoachIntake.place.title,
                    symbol: "mappin.and.ellipse", menu: .place)
            }

            workbenchCoachGroup(tr("Level & preferences", "Nivå og ønsker")) {
                workbenchCoachRow(tr("Further customization", "Ytterligere tilpasning"),
                    value: editorDestination.isShared ? tr("Shared training level", "Felles treningsnivå") : tr("Goals, preferences & level", "Mål, øvelsesønsker og nivå"),
                    symbol: "slider.horizontal.3", menu: .additional)
            }

            if editorDestination.isShared {
                Label(tr("Shared workout · no personal history or weights", "Fellesøkt · uten personlig historikk eller vektmål"), systemImage: "person.2")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Builds the workout, and takes it into use once it is shown.
    private func workbenchCoachBar(healthWorkouts: [WorkoutSummary], showChoices: @escaping () -> Void) -> some View {
        let proposal = workbenchCoachDrafts.first
        let working = workbenchCoachRecoveryRequest != nil
        let title: String
        if proposal != nil {
            title = workbenchCoachImproving ? tr("Add exercises", "Legg til øvelser") :
                (workbenchCoachOriginal.isEmpty ? tr("Use workout", "Bruk økten") : tr("Replace with new workout", "Erstatt med ny økt"))
        } else if working {
            title = workbenchCoachImproving ? tr("Finding additions", "Finner tillegg") : tr("Building your workout", "Bygger økten din")
        } else {
            title = workbenchCoachImproving ? tr("Suggest additions", "Foreslå tillegg") : tr("Build my workout", "Bygg min økt")
        }
        return ATHLTHCoachBuildBar(
            title: title, symbol: proposal == nil ? "sparkles" : "checkmark", isWorking: working,
            accent: studioAccent, background: studioBackground,
            onChoices: proposal == nil ? nil : showChoices
        ) {
            guard let draft = proposal else {
                generateWorkbenchSuggestions(healthWorkouts: healthWorkouts)
                return
            }
            if !workbenchCoachImproving && !workbenchCoachOriginal.isEmpty {
                workbenchCoachReplacement = draft
            } else {
                applyWorkbenchCoachDraft(draft)
            }
        }
    }

    private func workbenchCoachOption(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(studioInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(studioAccent)
                    .accessibilityHidden(true)
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 48)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func workbenchCoachDurationOption(_ minutes: Int) -> some View {
        let selected = workbenchCoachIntake.minutes == minutes
        return Button {
            workbenchCoachSetMinutes(minutes)
        } label: {
            HStack(spacing: 5) {
                Text("\(minutes) min")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(selected ? Color.white : studioInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(selected ? studioAccent : ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("athlth-workbench-coach-duration-\(minutes)")
    }

    private func workbenchCoachMenuTitle(_ menu: WorkbenchCoachMenu) -> String {
        switch menu {
        case .muscles: return tr("Muscle groups", "Muskelgrupper")
        case .format, .endurance: return tr("Training method", "Treningsmetode")
        case .recovery: return tr("Recovery type", "Restitusjonsform")
        case .duration: return workbenchCoachImproving ? tr("Extra time", "Tid til tillegg") : tr("Duration", "Treningslengde")
        case .place: return tr("Location", "Treningssted")
        case .additional: return tr("Further customization", "Ytterligere tilpasning")
        }
    }

    private func workbenchCoachSetMinutes(_ minutes: Int) {
        var next = workbenchCoachIntake
        next.minutes = minutes
        if next.treadmillMinutes != nil {
            next.treadmillMinutes = ATHLTHCoachWorkoutMix.runMinutes(share: workbenchCoachRunShare, total: minutes)
        }
        workbenchCoachIntake = next
    }

    @ViewBuilder
    private func workbenchCoachMenuContent(_ menu: WorkbenchCoachMenu) -> some View {
        switch menu {
        case .muscles:
            Text(tr("Choose up to four muscle groups, or train the whole body.", "Velg inntil fire muskelgrupper, eller tren hele kroppen."))
                .font(.subheadline).foregroundStyle(.secondary)
            workbenchCoachOption(tr("Full body", "Helkropp"), selected: workbenchCoachIntake.activeMuscleGroups.isEmpty && workbenchCoachIntake.focus == .fullBody) {
                workbenchCoachIntake.focus = .fullBody
                workbenchCoachIntake.muscleGroups = nil
                workbenchCoachIntake.regionalFocus = nil
            }
            ForEach(ATHLTHCoachChatWorkoutIntake.MuscleGroup.allCases, id: \.self) { group in
                workbenchCoachOption(group.title, selected: workbenchCoachIntake.activeMuscleGroups.contains(group)) {
                    var next = workbenchCoachIntake
                    var groups = Set(next.activeMuscleGroups)
                    if groups.contains(group) { groups.remove(group) }
                    else if groups.count < 4 { groups.insert(group) }
                    next.focus = .fullBody
                    next.muscleGroups = groups.isEmpty ? nil : groups
                    next.regionalFocus = next.regionalFocus?.filter { groups.contains($0.group) }
                    if !groups.isEmpty { next.method = .traditional }
                    workbenchCoachIntake = next
                }
                .disabled(workbenchCoachIntake.activeMuscleGroups.count >= 4 && !workbenchCoachIntake.activeMuscleGroups.contains(group))
            }
        case .format:
            ForEach(workbenchCoachMethods, id: \.self) { method in
                workbenchCoachOption(method.title, selected: (workbenchCoachIntake.method ?? .traditional) == method) {
                    workbenchCoachIntake.method = method
                }
            }
            if workbenchCoachMethods.count == 1 {
                Text(tr("Grouped formats currently require a standalone full-body session.",
                        "Format krever foreløpig en egen helkroppsøkt."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(tr("Timed formats require recorded strength experience.", "Tidsstyrte formater krever registrert styrkeerfaring."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .endurance:
            ForEach(workbenchCoachEnduranceChoices) { choice in
                workbenchCoachOption(choice.title, selected: (workbenchCoachIntake.enduranceGoal ?? "automatic") == choice.rawValue) {
                    workbenchCoachIntake.enduranceGoal = choice.rawValue == "automatic" ? nil : choice.rawValue
                }
            }
        case .recovery:
            ForEach(workbenchCoachRecoveryChoices, id: \.0) { choice in
                workbenchCoachOption(choice.1, selected: (workbenchCoachIntake.recoveryGoal ?? "automatic") == choice.0) {
                    workbenchCoachIntake.recoveryGoal = choice.0
                }
            }
        case .duration:
            let minimum = workbenchCoachIntake.durationRange.lowerBound
            let maximum = workbenchCoachIntake.durationRange.upperBound
            Text("\(workbenchCoachIntake.minutes) min")
                .font(.system(.largeTitle, design: .rounded).weight(.semibold)).foregroundStyle(studioInk).monospacedDigit()
            Slider(value: Binding(get: { Double(workbenchCoachIntake.minutes) },
                                  set: { workbenchCoachSetMinutes(Int($0)) }),
                   in: Double(minimum)...Double(maximum), step: 5)
                .tint(studioAccent)
                .accessibilityLabel(tr("Workout duration", "Treningslengde"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: workbenchCoachDurationTileWidth), spacing: 8)], spacing: 8) {
                ForEach([5, 10, 15, 20, 30, 45, 60, 75, 90, 120, 150, 180].filter { (minimum...maximum).contains($0) }, id: \.self) { minutes in
                    workbenchCoachDurationOption(minutes)
                }
            }
            if workbenchCoachCombined {
                Text(tr("Time distribution", "Tidsfordeling")).font(.headline).foregroundStyle(studioInk)
                workbenchCoachMix
            }
            Text(tr("Coach fits the actual workout to your available time and training background. It may suggest a shorter session rather than add unnecessary load.",
                    "Coach tilpasser økten til tilgjengelig tid og treningsgrunnlag. Den kan foreslå en kortere økt fremfor unødvendig belastning."))
                .font(.caption).foregroundStyle(.secondary)
        case .place:
            ForEach([ATHLTHCoachChatPlanIntake.Place.gym, .home, .outdoors], id: \.self) { place in
                workbenchCoachOption(place.title, selected: workbenchCoachIntake.place == place) {
                    workbenchCoachPlaceTouched = true
                    workbenchCoachIntake.place = place
                    workbenchCoachIntake.enduranceGoal = nil
                }
                .disabled(!workbenchCoachPlaceAllowed(place, combined: workbenchCoachCombined))
                .accessibilityIdentifier("athlth-workbench-coach-place-\(place.rawValue)")
            }
            if usesDirectTrainTogetherSetup {
                Text(tr("The chosen location applies to the new exercises only.",
                        "Valgt treningssted gjelder bare de nye øvelsene."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if workbenchCoachCombined {
                Text(tr("Combined training currently requires a treadmill at the gym.", "Kombinasjonsøkter krever foreløpig tredemølle på treningssenter."))
                    .font(.caption).foregroundStyle(.secondary)
            } else if workbenchCoachIntake.isStrengthFocus {
                Text(tr("Home and outdoor strength use bodyweight exercises.", "Styrke hjemme og ute bruker kroppsvektøvelser."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .additional:
            if workbenchCoachIntake.isStrengthFocus {
                Text(tr("Training goal", "Treningsmål")).font(.headline).foregroundStyle(studioInk)
                ForEach(["general", "hypertrophy", "maximal strength"], id: \.self) { goal in
                    let title = goal == "hypertrophy" ? tr("Muscle growth", "Muskelvekst") :
                        goal == "maximal strength" ? tr("Maximal strength", "Maksimal styrke") :
                        tr("Balanced strength", "Balansert styrke")
                    workbenchCoachOption(title, selected: (workbenchCoachIntake.strengthGoal ?? "general") == goal) {
                        workbenchCoachIntake.strengthGoal = goal == "general" ? nil : goal
                    }
                }
                Text(tr("Exercise preferences", "Øvelsesønsker")).font(.headline).foregroundStyle(studioInk)
                TextField(tr("Include exercises", "Øvelser du vil ha med"), text: Binding(
                    get: { (workbenchCoachIntake.requiredExerciseNames ?? []).joined(separator: ",") },
                    set: { workbenchCoachIntake.requiredExerciseNames = $0.isEmpty ? nil : $0.components(separatedBy: ",") }))
                    .textFieldStyle(.roundedBorder)
                TextField(tr("Avoid exercises", "Øvelser du vil unngå"), text: Binding(
                    get: { (workbenchCoachIntake.excludedExerciseNames ?? []).joined(separator: ",") },
                    set: { workbenchCoachIntake.excludedExerciseNames = $0.isEmpty ? nil : $0.components(separatedBy: ",") }))
                    .textFieldStyle(.roundedBorder)
                Text(tr("Use library names, separated by commas.", "Bruk navn fra biblioteket, adskilt med komma."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(tr("Experience", "Erfaring")).font(.headline).foregroundStyle(studioInk)
            ForEach(ATHLTHCoachChatPlanIntake.Experience.allCases, id: \.self) { experience in
                workbenchCoachOption(experience.title, selected: workbenchCoachIntake.experience == experience) {
                    workbenchCoachIntake.experience = experience
                }
            }
            if !editorDestination.isShared {
                Label(tr("Coach uses training history and recovery only with your permission.",
                         "Coach bruker treningshistorikk og restitusjon når du har gitt tillatelse."), systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func workbenchCoachMenuSheet(_ menu: WorkbenchCoachMenu) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) { workbenchCoachMenuContent(menu) }
                    .padding(20).frame(maxWidth: 540).frame(maxWidth: .infinity)
            }
            .background(studioBackground)
            .navigationTitle(workbenchCoachMenuTitle(menu))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { workbenchCoachMenu = nil }.fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func applyWorkbenchCoachDraft(_ draft: ATHLTHCoachChatWorkoutDraft) {
        guard session.signedIn, session.profile.userID == workbenchCoachOwner,
              blocks == workbenchCoachOriginal,
              blocks.map(\.editorDragID) == workbenchCoachOriginal.map(\.editorDragID),
              ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(draft.workout, library: exerciseLibrary.selectableExercises),
              workbenchCoachPlaceAllowed(workbenchCoachIntake.place, combined: workbenchCoachCombined)
        else {
            workbenchCoachNotice = tr("The workout or library has changed. Generate again.", "Økten eller biblioteket er endret. Lag et nytt forslag.")
            return
        }
        let workout = draft.workout
        if workbenchCoachImproving {
            let additions = libraryImportRecipe(workout)
            guard !additions.isEmpty,
                  allowsMixedRunningContent || ATHLTHStrengthModeAvailability.canImport(
                    additions, initialActivity: initialActivity, containsStrength: hasStrength)
            else {
                workbenchCoachNotice = tr("These additions do not fit the workout.", "Tilleggene passer ikke i denne økten.")
                return
            }
            let revised = ATHLTHPlannedWorkoutMetrics.coachAppending(
                additions.map { preparedEnvironmentBlock($0) }, to: blocks, phase: workbenchCoachSupplementPhase)
            guard ATHLTHPlannedWorkoutMetrics.coachPreservesOriginal(blocks, in: revised) else {
                workbenchCoachNotice = tr("The additions would change existing exercises.", "Tilleggene ville endret øvelsene du allerede har valgt.")
                return
            }
            var candidate = workoutSnapshot()
            candidate.workoutBlocks = revised
            let profile = ATHLTHUnifiedActivityProfile(blocks: revised, fallbackKind: candidate.kind)
            candidate.kind = profile.workoutKind
            candidate.workoutCategory = profile.category
            candidate.durationMinutes = ATHLTHWorkoutDurationEstimator.previewSeconds(for: revised).map { Int(ceil($0 / 60)) }
            if usesDirectTrainTogetherSetup {
                candidate.trainTogetherIndoor = ATHLTHPlannedWorkoutMetrics.sharedIndoorFlag(
                    for: revised, defaultIndoor: studioBasicRunEnvironment != .outdoor)
            }
            if let issue = onValidateSave?(candidate) {
                workbenchCoachNotice = issue
                return
            }
            blocks = revised
            studioVisiblePhases.formUnion(revised.map(\.resolvedPhase))
            manualDurationMinutes = nil
            durationInputText = ""
            studioBasicOwnedBlockIDs.removeAll()
            studioBasicRunMode = ATHLTHBasicFreeRunPolicy.initialMode(blocks: blocks, routeID: selectedRouteID)
            studioBasicWorkoutTitle = nil
            savedToMyWorkouts = false
            persistWorkoutDraft()
            showingWorkbenchCoach = false
        } else {
            if let issue = onValidateSave?(workout) {
                workbenchCoachNotice = issue
                return
            }
            let before = blocks
            actionNotice = nil
            appendSavedWorkout(workout, coachEnvironment: usesDirectTrainTogetherSetup ? workbenchCoachSelectedEnvironment : nil,
                               replacingExisting: !before.isEmpty)
            if before != blocks || (!blocks.isEmpty && actionNotice == nil) {
                showingWorkbenchCoach = false
            } else {
                workbenchCoachNotice = actionNotice ?? tr("Could not build workout.", "Kunne ikke bygge økten.")
            }
        }
    }

    private func workbenchCoachProposal(_ draft: ATHLTHCoachChatWorkoutDraft) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(draft.workout.title).font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(studioInk).accessibilityAddTraits(.isHeader)
            if let minutes = draft.workout.durationMinutes {
                Text(tr("Estimated", "Estimert") + " \(minutes) min")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !workbenchCoachImproving, let duration = draft.durationDescription {
                Label(duration, systemImage: "clock")
                    .font(.caption.weight(.medium)).foregroundStyle(studioAccent)
            }
            if workbenchCoachImproving {
                Label(tr("Existing exercises are kept", "Eksisterende øvelser beholdes"), systemImage: "checkmark.shield")
                    .font(.caption.weight(.medium)).foregroundStyle(studioAccent)
            }
            ATHLTHCoachWorkoutRationale(blocks: draft.workout.resolvedWorkoutBlocks, kind: draft.workout.kind, reason: draft.recipeReason)
            ATHLTHWorkoutCompactOutlineView(
                blocks: ATHLTHUnifiedWorkout.editorBlocks(from: draft.workout),
                isRunning: draft.workout.kind == .running,
                showsExerciseArtwork: true, opensLibraryExerciseDetails: true,
                showsPhaseLabels: true, showsCoachWeightSuggestions: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    /// Waits until the new content is in place, so there is something to show.
    private func workbenchCoachScroll(_ reader: ScrollViewProxy, to target: String, anchor: UnitPoint) {
        Task { @MainActor in
            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.3)) {
                reader.scrollTo(target, anchor: anchor)
            }
        }
    }

    private func workbenchCoachSheet(healthWorkouts: [WorkoutSummary]) -> some View {
        NavigationStack {
            ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    workbenchCoachSetup.id("coach-choices")
                    .onChange(of: workbenchCoachIntake) { _, _ in
                        workbenchCoachRecoveryRequest = nil
                        workbenchCoachDrafts = []
                        workbenchCoachNotice = nil
                    }
                    .onChange(of: workbenchCoachSupplementPhase) { _, _ in
                        workbenchCoachRecoveryRequest = nil
                        workbenchCoachDrafts = []
                        workbenchCoachNotice = nil
                    }
                    if let notice = workbenchCoachNotice {
                        Label(notice, systemImage: "info.circle")
                            .font(.subheadline).foregroundStyle(studioInk)
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
                            .id("coach-notice")
                    }
                    ForEach(workbenchCoachDrafts) { draft in
                        workbenchCoachProposal(draft).id("coach-proposal")
                    }
                }.padding(20).frame(maxWidth: 650).frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                workbenchCoachBar(healthWorkouts: healthWorkouts) {
                    workbenchCoachScroll(reader, to: "coach-choices", anchor: .top)
                }
            }
            .onChange(of: workbenchCoachDrafts.first?.id) { _, shown in
                guard shown != nil else { return }
                workbenchCoachScroll(reader, to: "coach-proposal", anchor: .top)
            }
            .onChange(of: workbenchCoachNotice) { _, shown in
                guard shown != nil else { return }
                workbenchCoachScroll(reader, to: "coach-notice", anchor: .center)
            }
            }
            .background(studioBackground)
            .navigationTitle(workbenchCoachImproving ? tr("Improve workout", "Forbedre økten") : "ATHLTH Coach")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(tr("Replace the current workout?", "Erstatte den nåværende økten?"),
                isPresented: Binding(get: { workbenchCoachReplacement != nil },
                    set: { if !$0 { workbenchCoachReplacement = nil } }), titleVisibility: .visible) {
                Button(tr("Replace workout", "Erstatt økten"), role: .destructive) {
                    if let draft = workbenchCoachReplacement { applyWorkbenchCoachDraft(draft) }
                    workbenchCoachReplacement = nil
                }
                Button(tr("Cancel", "Avbryt"), role: .cancel) { workbenchCoachReplacement = nil }
            } message: {
                Text(tr("The existing exercises will be replaced by the new Coach workout.",
                        "Øvelsene du har valgt erstattes av den nye Coach-økten."))
            }
            .sheet(item: $workbenchCoachMenu) { menu in workbenchCoachMenuSheet(menu) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { showingWorkbenchCoach = false }
                }
            }
        }
    }

    private var workbenchPhaseOverview: some View {
        let presented = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
            for: blocks, visiblePhases: studioVisiblePhases
        )
        let phases = WorkoutPhaseKind.allCases.filter { phase in
            studioVisiblePhases.contains(phase) || presented.contains(phase)
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Workout overview", "Øktoversikt"))
                .font(.headline)
                .foregroundStyle(studioInk)
                .accessibilityAddTraits(.isHeader)
            if phases.isEmpty {
                Text(tr("Add a workout block to begin.", "Legg til en treningsblokk for å begynne."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(phases) { phase in
                let rows = zip(blocks, presented).compactMap { pair in
                    pair.1 == phase ? pair.0 : nil
                }
                let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(
                    for: rows, defaultActivity: initialActivity == .walking ? .walking : .running
                )
                HStack(spacing: 9) {
                    Image(systemName: phase.symbol)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(studioAccent)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(phase.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(studioInk)
                        Text(rows.isEmpty ? tr("Empty", "Tom") :
                            seconds.map(ATHLTHWorkoutDurationEstimator.conciseDuration) ?? tr("Open duration", "Åpen varighet"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(studioBackground, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("athlth-ipad-workbench-phase-overview")
    }

    /// Small Coach buttons under the main button at the bottom of the overview.
    @ViewBuilder
    private var overviewCoachActions: some View {
        if session.signedIn {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { overviewCoachButtons }
                VStack(spacing: 0) { overviewCoachButtons }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var overviewCoachButtons: some View {
        coachSmallButton(tr("Build with Coach", "Bygg med Coach"), symbol: "sparkles") {
            openWorkbenchCoach()
        }
        .accessibilityIdentifier("athlth-studio-universal-coach")
        if !blocks.isEmpty {
            coachSmallButton(tr("Improve with Coach", "Forbedre med Coach"), symbol: "checkmark.seal") {
                openWorkbenchCoach(improving: true)
            }
            .accessibilityIdentifier("athlth-studio-review-coach")
        }
    }

    private func coachSmallButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
                Text(title)
                    .lineLimit(1)
                    .fixedSize()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(ATHLTHPlanDesign.outline.opacity(0.8), lineWidth: 0.8)
            }
            // Looks small, but keeps the full height for a finger.
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(ATHLTHOverviewActionPressStyle())
    }

    private func workbenchAction(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: symbol).foregroundStyle(studioAccent)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(studioInk)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(studioAccent)
            }
            .padding(10)
            .frame(minHeight: 44)
            .background(studioBackground, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var workbenchInspector: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(studioAdvanced ? tr("Edit block", "Rediger blokk") : tr("Edit step", "Rediger deløkt"))
                    .font(.headline)
                    .foregroundStyle(studioInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if inlineStudioStepID != nil || inlineStudioIntervalID != nil {
                    Button {
                        inlineStudioStepID = nil
                        inlineStudioIntervalID = nil
                        persistWorkoutDraft()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(studioAccent)
                            .frame(width: 32, height: 32)
                            .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Close details", "Lukk detaljer"))
                    .accessibilityIdentifier("athlth-ipad-workbench-close-inspector")
                }
            }
            if let group = inlineStudioIntervalID,
               let summary = ATHLTHIntervalRecipeEditing.summary(for: group, in: blocks) {
                Text(summary.displayName).font(.title2.weight(.semibold))
                Stepper(tr("Repetitions", "Repetisjoner") + ": \(summary.rounds)", value: Binding(
                    get: { ATHLTHIntervalRecipeEditing.summary(for: group, in: blocks)?.rounds ?? summary.rounds },
                    set: { updateWorkbenchInterval(group, rounds: $0, finalRecovery: summary.hasFinalRecovery) }
                ), in: 1...max(1, ATHLTHIntervalRecipeEditing.maximumRounds(
                    availableBlocks: ATHLTHIntervalRecipeEditing.maximumEditableBlocks - blocks.filter { $0.groupID != group }.count,
                    finalRecovery: summary.hasFinalRecovery
                )))
                Toggle(tr("Recovery after final effort", "Pause etter siste drag"), isOn: Binding(
                    get: { ATHLTHIntervalRecipeEditing.summary(for: group, in: blocks)?.hasFinalRecovery ?? false },
                    set: { updateWorkbenchInterval(group, rounds: summary.rounds, finalRecovery: $0) }
                )).tint(studioAccent)
                    .disabled(!summary.hasFinalRecovery &&
                        summary.rounds * 2 + blocks.filter { $0.groupID != group }.count > ATHLTHIntervalRecipeEditing.maximumEditableBlocks)
                let members = blocks.filter { $0.groupID == group }
                Picker(tr("Step", "Deløkt"), selection: Binding<UUID?>(
                    get: { inlineStudioStepID },
                    set: { inlineStudioStepID = $0 }
                )) {
                    Text(tr("Choose step", "Velg deløkt")).tag(nil as UUID?)
                    ForEach(Array(members.enumerated()), id: \.element.editorDragID) { item in
                        Text("\(item.offset + 1). " + ATHLTHWorkoutNameSuggestion.displayStepTitle(item.element))
                            .tag(Optional(item.element.editorDragID))
                    }
                }
                .pickerStyle(.menu)
                .tint(studioAccent)
                Button(tr("Copy first effort targets to all", "Kopier mål fra første drag til alle")) {
                    if let updated = ATHLTHIntervalRecipeEditing.copyingFirstEffortTargets(in: blocks, groupID: group) {
                        blocks = updated
                        persistWorkoutDraft()
                    }
                }.buttonStyle(.bordered)
                Divider()
            }
            if let id = inlineStudioStepID,
               let index = blocks.firstIndex(where: { $0.editorDragID == id }) {
                studioStepSummary(index)
                AnyView(blockDetails(index, inlineInspector: true, summaryHeader: true))
                    .id(id)
                Group {
                    workbenchAction(blocks[index].spotifyTrack?.title ?? tr("Music for this segment", "Musikk for denne øktdelen"), symbol: "music.note") {
                        showingStudioStepSongPicker = true
                    }
                    if blocks[index].spotifyTrack != nil {
                        Button(tr("Remove music", "Fjern musikk"), role: .destructive) {
                            blocks[index].spotifyTrack = nil
                            persistWorkoutDraft()
                        }
                    }
                }
            } else if inlineStudioIntervalID == nil {
                ContentUnavailableView(tr("Choose a workout block", "Velg en treningsblokk"),
                                       systemImage: "slider.horizontal.3",
                                       description: Text(tr("Edit duration, targets and exercises here.", "Rediger varighet, mål og øvelser her.")))
            }
        }
        .accessibilityIdentifier("athlth-ipad-workbench-step-inspector")
        .sheet(isPresented: $showingStudioStepSongPicker.keepingPresentedWhenInactive(scenePhase)) {
            if let id = inlineStudioStepID, let index = blocks.firstIndex(where: { $0.editorDragID == id }) {
                ATHLTHSpotifyMusicChooser(blocks: $blocks, scopes: [
                    .step(blocks[index].editorDragID),
                    .category(ATHLTHSpotifyStepSongAssignment.section(of: blocks[index])),
                    .everyStep
                ])
            }
        })
    }

    private func updateWorkbenchInterval(_ group: UUID, rounds: Int, finalRecovery: Bool) {
        if let updated = ATHLTHIntervalRecipeEditing.changing(
            blocks, groupID: group, rounds: rounds, finalRecovery: finalRecovery
        ) {
            blocks = updated
            if !blocks.contains(where: { $0.editorDragID == inlineStudioStepID }) {
                inlineStudioStepID = blocks.first(where: { $0.groupID == group })?.editorDragID
            }
            persistWorkoutDraft()
        }
    }

    private var singleColumnEditorContent: AnyView {
        AnyView(
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if studioAdvanced {
                        studioPlanWorkspace
                    } else {
                        AnyView(simplePlannedWorkoutComposer)
                    }
                    builderTrainingPlace
                    if focusedPlannerDay == nil, let actionNotice {
                        Label(actionNotice, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(studioAccent)
                    }
                    if !studioAdvanced {
                        activeWorkoutExtrasSection
                        workoutGearSection
                    }
                    if draftNotice {
                        Label(tr("Recovered saved draft", "Gjenopprettet lagret utkast"),
                              systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(studioAccent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
                .frame(maxWidth: compactPlanWorkoutSettings ? .infinity :
                    (studioFullscreenEditing ? 1280 : 720))
                .frame(maxWidth: .infinity)
            }
            .background(studioBackground.ignoresSafeArea())
            .accessibilityIdentifier("athlth-workout-studio-scroll")
        )
    }

    private var wideLibraryPickerSizing: ATHLTHWideLibraryPickerSizing {
        // The active window clamps the proposal in Stage Manager. Use the
        // device width so a regular-width iPad is nearly edge to edge while
        // leaving the card's rounded corners and native swipe gesture.
        let inset: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 32 : 0
        return ATHLTHWideLibraryPickerSizing(
            width: max(320, UIScreen.main.bounds.width - inset)
        )
    }

    private var editorWithPresentation: AnyView {
        AnyView(editorScrollContent
            .sheet(isPresented: $showingWorkbenchCoach) {
                if editorDestination.isShared {
                    workbenchCoachSheet(healthWorkouts: [])
                } else {
                    ATHLTHCoachWorkoutEvidenceReader { workouts in
                        workbenchCoachSheet(healthWorkouts: workouts)
                    }
                }
            }
            .onChange(of: session.profile.userID) { _, _ in
                inlineFriendPlan = .init()
                workbenchCoachReplacement = nil
                selectedExerciseReplacement = nil
                showingWorkbenchCoach = false
                workbenchCoachOwner = nil
                workbenchCoachDrafts = []
                workbenchCoachMenu = nil
            }
            .onChange(of: session.signedIn) { _, signedIn in
                if !signedIn {
                    inlineFriendPlan = .init()
                    showingWorkbenchCoach = false
                    workbenchCoachOwner = nil
                    workbenchCoachDrafts = []
                    workbenchCoachMenu = nil
                }
            }
            .disabled(quickStartBusy || collaborationInviteSending)
            // Keep access to the detailed builder pinned while scrolling.
            // The overview and builder share the current workout draft.
            .safeAreaInset(edge: .top, spacing: 0) {
                if studioFullscreenEditing {
                    HStack(spacing: 8) {
                        Group {
                            if studioAdvanced && studioPanelCount > 1 && workbenchHistory.hasAvailableAction {
                                workbenchHistoryBar
                            } else {
                                Color.clear.frame(width: 1, height: 1)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(studioAdvanced ? tr("Workout builder", "Øktbygger") : tr("Workout overview", "Øktoversikt"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHPlanDesign.accentInk)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 2) {
                            if !studioAdvanced && compactPlanWorkoutSettings {
                                AnyView(compactLibrarySaveButton)
                            }
                            if !studioAdvanced {
                                AnyView(workoutExtrasMenu)
                                    .accessibilityIdentifier("athlth-ipad-plan-workout-settings")
                            }
                            workoutBuilderToolbarButton
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, studioAdvanced && studioPanelCount > 1 ? 0 : 2)
                    .disabled(quickStartBusy)
                    .background(studioBackground)
                    .overlay(alignment: .bottom) {
                        (usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline).opacity(0.35)
                            .frame(height: 0.6)
                            .allowsHitTesting(false)
                    }
                }
            }
            .onChange(of: studioBasicDate) { _, value in
                if let focusedPlannerDay {
                    let normalized = ATHLTHStudioDayChangePolicy.timeOnDay(value, day: focusedPlannerDay)
                    if normalized != value {
                        studioBasicDate = normalized
                        return
                    }
                }
                // Date/time in the shared details card is authoritative for
                // both Basic and Advanced, and the scheduled session is
                // updated through the existing parent callback.
                if plannedDate != nil {
                    onScheduledTimeChanged?(value)
                }
            }
            .onChange(of: studioBasicRunEnvironment) { _, _ in
                guard initialActivity == .running || initialActivity == .walking else { return }
                synchronizeRunningEnvironment()
            }
            .onChange(of: studioBasicRunMode) { _, mode in
                guard !studioAdvanced,
                      initialActivity == .running else { return }
                // Only content added by the previous Basic selection is
                // cleared; pre-existing edited exercise rows are preserved.
                removeBasicOwnedBlocks()
                if mode != .route {
                    selectedRouteID = nil
                    studioBasicGhostSelected = false
                }
                if mode != .structured {
                    studioBasicWorkoutTitle = nil
                    studioBasicGoalSelected = false
                } else if studioBasicGoalSelected {
                    replaceBasicRunningGoal()
                }
            }
            .onChange(of: studioBasicGoalKind) { _, _ in replaceBasicRunningGoal() }
            .onChange(of: studioBasicGoalDistance) { _, _ in replaceBasicRunningGoal() }
            .onChange(of: studioBasicGoalMinutes) { _, _ in replaceBasicRunningGoal() }
            .onChange(of: studioBasicGoalPace) { _, _ in replaceBasicRunningGoal() }
            .onChange(of: studioBasicGoalZone) { _, _ in replaceBasicRunningGoal() }
            .onChange(of: studioBasicGhostMinutes) { _, minutes in
                guard studioBasicGhostSelected else { return }
                ghostDraft.enabled = true
                ghostDraft.setTargetTimeText(
                    GhostTargetTimeFormatter.string(TimeInterval(minutes * 60)),
                    distanceKilometers: activeRoute?.distanceKilometers
                )
            }
            .confirmationDialog(
                tr("Use this complete workout?", "Bruke denne treningsøkten?"),
                isPresented: $confirmingBasicLibraryReplacement,
                titleVisibility: .visible
            ) {
                Button(tr("Replace the current workout", "Erstatt eksisterende økt"), role: .destructive) {
                    if let workout = pendingBasicLibraryWorkout {
                        applyBasicLibraryWorkout(workout)
                    }
                    pendingBasicLibraryWorkout = nil
                }
                Button(tr("Add to existing workout", "Legg til i eksisterende økt")) {
                    if let workout = pendingBasicLibraryWorkout {
                        appendSavedWorkout(workout)
                    }
                    pendingBasicLibraryWorkout = nil
                }
                Button(tr("Cancel", "Avbryt"), role: .cancel) {
                    pendingBasicLibraryWorkout = nil
                }
            } message: {
                Text(tr("Replace all existing content or add each part of the selected workout to its matching section.",
                        "Erstatt alt eksisterende innhold, eller legg oppvarming, hoveddel og avslutning til i sine respektive kategorier."))
            }
            .sheet(isPresented: $showingBlockPicker.keepingPresentedWhenInactive(scenePhase), onDismiss: {
                guard !showingBlockPicker else { return }
                showingPickerTrainingForms = false
                blockPickerPage = .all
                if pendingStandaloneExercise {
                    pendingStandaloneExercise = false
                    if addingOtherRunningContent {
                        exerciseTargetGroupID = nil
                        pendingNewGroupKind = nil
                        if initialActivity == .strength {
                            showingRunningExercisePicker = true
                        } else {
                            showingExercisePicker = true
                        }
                    } else {
                        openExercisePicker()
                    }
                } else if let kind = pendingFormatChoice {
                    pendingFormatChoice = nil
                    chooseWorkoutFormat(kind, phase: selectedPhase)
                } else if let group = pendingExerciseChoice {
                    pendingExerciseChoice = nil
                    switch group {
                    case .superset: createSuperset()
                    case .circuit: createCircuit()
                    case .emom, .amrap, .dropSet: createStrengthMode(group)
                    case .intervals: openExercisePicker()
                    }
                } else if pendingSavedWorkoutPicker {
                    pendingSavedWorkoutPicker = false
                    savedWorkoutActivityScope = addingOtherRunningContent
                        ? .additional(for: initialActivity) : .primary(for: initialActivity)
                    showingSavedWorkoutPicker = true
                }
                addingOtherRunningContent = false
            }) {
                blockPickerSheet
            }
            .sheet(isPresented: $showingSavedWorkoutPicker.keepingPresentedWhenInactive(scenePhase), onDismiss: {
                // An intentional swipe/Close must restore the SAME workout
                // builder, not reopen the picker on the next scene activation.
                if (scenePhase == .active || (studioFullscreenEditing && !studioActuallyBackgrounded)) &&
                   resumeAuxiliarySheetAfterWake == "savedWorkoutPicker" {
                    resumeAuxiliarySheetAfterWake = nil
                }
                persistWorkoutDraft()
                if pendingBasicLibraryWorkout != nil {
                    confirmingBasicLibraryReplacement = true
                }
            }) {
                Group {
                        NavigationStack {
                            ATHLTHUnifiedWorkoutsLibraryView(
                                onSelectPlanned: { workout in
                                    showingSavedWorkoutPicker = false
                                    guard effectiveSavedWorkoutScope.includes(workout) else {
                                        actionNotice = tr("Choose a workout matching this activity.", "Velg en økt som passer treningsformen.")
                                        return
                                    }
                                    selectSavedWorkout(workout)
                                },
                                initialCategory: studioAdvanced ? nil : (savedWorkoutActivityScope.initialCategory ??
                                    (savedWorkoutActivityScope == .all ? initialActivity : nil)),
                                activityScope: effectiveSavedWorkoutScope
                            )
                            .navigationTitle(tr("Add workout", "Legg til treningsøkt"))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button(tr("Close", "Lukk")) {
                                        showingSavedWorkoutPicker = false
                                    }
                                }
                            }
                        }
                }
                // Use a wide iPad page sheet instead of the narrow form
                // popup. Native drag-to-dismiss keeps the underlying
                // exercise draft, scroll position and selected mode alive.
                .presentationSizing(wideLibraryPickerSizing)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
            }
            .sheet(isPresented: $showingStudioRoutePicker.keepingPresentedWhenInactive(scenePhase)) {
                NavigationStack {
                    RouteLibraryListView(source: .database, savingRouteIsOptional: true, onSelect: { route in
                        session.holdWorkoutRoute(route)
                        useRoute(route, in: studioRoutePhase)
                        showingStudioRoutePicker = false
                    })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Close", "Lukk")) { showingStudioRoutePicker = false }
                        }
                    }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingStudioRouteBuilder.keepingPresentedWhenInactive(scenePhase)) {
                RunRouteBuilderView(onSavedRoute: { route in
                    session.holdWorkoutRoute(route)
                    useRoute(route, in: studioRoutePhase)
                }, selectsRouteForWorkout: true, savingRouteIsOptional: true)
            }
            .sheet(item: $selectedWorkoutExtra.keepingPresentedItemWhenInactive(scenePhase)) { destination in
                switch destination {
                case .gear:
                    NavigationStack {
                        ScrollView {
                            WorkoutGearSelectionCard(
                                selectedGearIDs: $selectedWorkoutGearIDs,
                                activity: initialActivity == .walking ? .walking : .running
                            )
                            .padding(16)
                        }
                        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
                        .navigationTitle(tr("Workout gear", "Utstyr for økten"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(tr("Done", "Ferdig")) {
                                    selectedWorkoutExtra = nil
                                }
                            }
                        }
                    }
                case .friendMeetingPoint:
                    ATHLTHCompetitionMeetingPointPicker(
                        settings: .constant(.init()),
                        initialSharedPoint: inlineFriendPlan.meetingPoint,
                        onSaveSharedPoint: { point in
                            inlineFriendPlan.meetingPoint = inlineFriendPlan.physicalMeetup ? point : nil
                            persistWorkoutDraft()
                            return nil
                        },
                        confirmsNearbySelection: true
                    )
                case .trainingPlace:
                    ATHLTHCompetitionMeetingPointPicker(
                        settings: .constant(.init()),
                        initialSharedPoint: overviewTrainingPlace,
                        onSaveSharedPoint: { point in
                            applyTrainingPlace(point)
                            return nil
                        },
                        confirmsNearbySelection: true,
                        screenTitle: tr("Choose training place", "Velg treningssted"),
                        removalTitle: tr("Remove training place", "Fjern treningssted")
                    )
                case .spotify:
                    ATHLTHWorkoutSpotifyOptionsSheet(
                        playlist: workoutPlaylistBinding,
                        autoplay: $spotifyAutoplayOnStart,
                        intervalTrack: $spotifyIntervalTrack,
                        supportsIntervals: blocks.contains {
                            $0.kind == .run && $0.cardioActivity != .walking
                        },
                        workoutSteps: $blocks
                    )
                case .basicExercise:
                    ATHLTHWorkoutTargetsQuickSheet(
                        blocks: $blocks, advanced: false,
                        includedBlockIDs: selectedBasicTargetBlockIDs ?? [],
                        exerciseTitle: selectedBasicExerciseTitle,
                        routeLockedBlockIDs: Set(blocks.indices.compactMap { index in
                            routeForRunBlock(index) != nil ? blocks[index].editorDragID : nil
                        })
                    )
                case .audioCoach:
                    NavigationStack {
                        ScrollView {
                            PerWorkoutAudioCoachView(
                                draft: $audioCoachDraft,
                                showRouteOptions: activeRoute != nil,
                                showStructuredOptions: !blocks.isEmpty
                            )
                            .environment(\.athlthAudioCoachSaveAndClose) {
                                // Close only the nested coach sheet, then
                                // checkpoint the latest session configuration.
                                // Persisting after clearing the destination
                                // also restores the workout editor, not Coach,
                                // if the app is reopened immediately.
                                selectedWorkoutExtra = nil
                                // Saving is an intentional exit. Clear any
                                // stale background-resume marker so reopening
                                // does not return to the just-closed Coach.
                                resumeAuxiliarySheetAfterWake = nil
                                persistWorkoutDraft()
                            }
                        }
                    }
                case .motion:
                    if canOpenMotionSettings {
                        NavigationStack {
                            ATHLTHMotionSettingsView()
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button(tr("Done", "Ferdig")) {
                                            selectedWorkoutExtra = nil
                                            resumeAuxiliarySheetAfterWake = nil
                                            persistWorkoutDraft()
                                        }
                                    }
                                }
                        }
                    }
                case .ghostRace:
                    NavigationStack {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                PerWorkoutGhostView(draft: $ghostDraft, route: activeRoute)
                                if initialActivity == .running {
                                    ATHLTHIntervalGhostSettingsView(
                                        configuration: $intervalGhostConfiguration,
                                        blocks: $blocks
                                    )
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(tr("Done", "Ferdig")) {
                                        persistWorkoutDraft()
                                        selectedWorkoutExtra = nil
                                    }
                                }
                            }
                    }
                case .navigation:
                    NavigationStack {
                        PerWorkoutRouteGuardianView(draft: $routeGuardianDraft)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(tr("Done", "Ferdig")) {
                                        persistWorkoutDraft()
                                        selectedWorkoutExtra = nil
                                    }
                                }
                            }
                    }
                }
            }
            .sheet(item: $studioStepEditorSelection.keepingPresentedItemWhenInactive(scenePhase), onDismiss: {
                guard studioStepEditorSelection == nil else { return }
                // An intentional dismissal must not re-open a saved step.
                if scenePhase == .active || (studioFullscreenEditing && !studioActuallyBackgrounded) {
                    if resumeAuxiliarySheetAfterWake?.hasPrefix("step:") == true {
                        resumeAuxiliarySheetAfterWake = nil
                    }
                    persistWorkoutDraft()
                }
            }) { selection in
                studioStepEditorSheet(selection)
            }
            .sheet(isPresented: $showingCopyPicker.keepingPresentedWhenInactive(scenePhase)) {
                copyPickerSheet
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if blocks.exceedsExecutionLimit {
                    VStack(spacing: 4) {
                        Text([WorkoutTemplateBlock].executionLimitMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        if !studioAdvanced { overviewCoachActions }
                    }
                    .padding()
                    .background(ATHLTHTheme.card)
                } else if studioAdvanced {
                    // Only the overview can save, invite or launch recording.
                    EmptyView()
                } else if let quickStartFooter {
                    VStack(spacing: 4) {
                        if let actionNotice {
                            Text(actionNotice)
                                .font(.caption)
                                .foregroundStyle(studioAccent)
                                .padding(.horizontal, 12)
                        }
                        saveIssueHint
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                        quickStartFooter(canSave, requiresDetailedExecution, prepareQuickStartSnapshot)
                        overviewCoachActions
                    }
                    .background { studioBackground.ignoresSafeArea(edges: .bottom) }
                } else {
                    saveBar
                }
            }
            .navigationTitle(studioAdvanced ? tr("Workout builder", "Øktbygger") : tr("Workout overview", "Øktoversikt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !studioFullscreenEditing {
                    ToolbarItem(placement: .principal) {
                        Text(studioAdvanced ? tr("Workout builder", "Øktbygger") : tr("Workout overview", "Øktoversikt"))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ATHLTHCompactToolbarItem(placement: .confirmationAction) {
                        HStack(spacing: 0) {
                            if !studioAdvanced {
                                AnyView(workoutExtrasMenu)
                                    .accessibilityIdentifier("athlth-workout-extra-settings")
                            }
                            workoutBuilderToolbarButton
                        }
                        .disabled(quickStartBusy)
                    }
                }
                ATHLTHCompactToolbarItem(placement: .cancellationAction, isVisible: !studioAdvanced) {
                    if !studioAdvanced {
                    Button {
                        if draftContext.hasPrefix("coach-proposal-") {
                            closeCoachProposalEditor()
                        } else if ATHLTHScratchComposerPresentationPolicy.requiresExitDecision(
                            isScratchHost: onCloseRequested != nil || draftContext.hasPrefix("ipad-focused-day-"),
                            hasEdits: !blocks.isEmpty || !title.isEmpty ||
                                selectedRouteID != nil || !studioVisiblePhases.isEmpty
                        ) {
                            showingDiscardConfirmation = true
                        } else {
                            closeWorkoutEditor()
                        }
                    } label: {
                        Text(tr("Cancel", "Avbryt"))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(quickStartBusy)
                    .accessibilityIdentifier("athlth-workout-studio-cancel")
                    }
                }
            }
            .sheet(
                isPresented: $showingDiscardConfirmation.keepingPresentedWhenInactive(scenePhase),
                onDismiss: {
                    guard !showingDiscardConfirmation else { return }
                    guard closeAfterDraftDecision else {
                        onKeepEditingInline?()
                        return
                    }
                    closeAfterDraftDecision = false
                    closeWorkoutEditor()
                }
            ) {
                if focusedPlannerDay != nil {
                    ATHLTHFocusedWorkoutDraftDecisionSheet(
                        destination: draftDestinationDate,
                        onKeepEditing: { showingDiscardConfirmation = false },
                        onSaveDraftAndClose: { keepDraftAndClose() },
                        onDiscard: { discardDraftAndClose() }
                    )
                } else {
                    ATHLTHDiscardDraftSheet(
                        kind: onCloseRequested != nil ? .standaloneWorkoutDraft : .workout,
                        onKeepEditing: { showingDiscardConfirmation = false },
                        onSaveDraftAndClose: { keepDraftAndClose() },
                        onDiscard: { discardDraftAndClose() }
                    )
                }
            }
            .sheet(item: $newIntervalFormat.keepingPresentedItemWhenInactive(scenePhase),
                   onDismiss: discardDismissedIntervalFormat) { draft in
                intervalFormatEditor(draft)
            }
            .sheet(item: $basicFormatSelection, onDismiss: {
                guard let id = basicFormatStepAfterDismiss else { return }
                basicFormatStepAfterDismiss = nil
                Task { @MainActor in
                    await Task.yield()
                    openStudioStepEditor(blockID: id)
                }
            }) { selection in
                basicFormatDetail(selection.id, scopedRecovery: selection.scopedRecovery)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $quickStepDraft) { original in
                ATHLTHStudioQuickStepSheet(original: original) { revised in
                    guard let index = blocks.firstIndex(where: { $0.editorDragID == original.editorDragID }), blocks[index] == original else { return }
                    if revised.isIndoor != original.isIndoor {
                        manualEnvironmentStepIDs.insert(original.editorDragID)
                    }
                    blocks[index] = revised
                    persistWorkoutDraft()
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $selectedExerciseInfo.keepingPresentedItemWhenInactive(scenePhase)) { block in
                ATHLTHLinkedExerciseDetailView(block: block)
            }
            .onChange(of: selectedExerciseInfo == nil) { _, closed in
                if closed { overviewExerciseTargetIDs = []; persistWorkoutDraft() }
            }
            .sheet(item: $selectedExerciseReplacement) { block in
                StudioAlternativePicker(
                    original: block.title,
                    choices: replacementOptions(for: block),
                    reference: ATHLTHExerciseReferenceResolver.resolve(block, in: exerciseLibrary.selectableExercises)
                ) { entry in
                    replaceCompatibleExercise(block, with: entry)
                }
            }
            .sheet(isPresented: $showingExercisePicker.keepingPresentedWhenInactive(scenePhase), onDismiss: {
                if scenePhase == .active || (studioFullscreenEditing && !studioActuallyBackgrounded) {
                    resumeExercisePickerAfterWake = false
                }
                persistWorkoutDraft()
            }) {
                NavigationStack {
                    if let groupID = exerciseTargetGroupID,
                       let kind = blocks.first(where: { $0.groupID == groupID })?.groupKind ?? pendingNewGroupKind,
                       kind.isStrengthGroup {
                        formatExercisePicker(groupID: groupID, kind: kind)
                    } else {
                    ExerciseLibraryView(
                        source: nil,
                        insertionPhase: selectedPhase,
                        onSelectCompound: configuringStrengthFormat || exerciseTargetGroupID != nil ? nil : { recipe in
                            appendRunningExerciseBlocks(ATHLTHIntervalRecipeEditing.forEditing(recipe))
                            exercisesAddedInPicker += 1
                        },
                        selectionTitle: configuringStrengthFormat ? (pendingNewGroupKind?.title ?? tr("Add Exercise", "Legg til øvelse")) : tr("Add Exercise", "Legg til øvelse"),
                        selectedExerciseCounts: exerciseCountsInWorkout,
                        selectionActionTitle: tr("Add to workout", "Legg til i økten"),
                        onSelect: { entry in
                        // Explicitly choosing an exercise switches away from
                        // an isolated free-strength block; it never leaves a
                        // hidden 45-minute activity in the resulting recipe.
                        if !configuringStrengthFormat && !studioAdvanced &&
                           initialActivity == .strength &&
                           blocks.count == 1 &&
                           blocks.first.map(
                               ATHLTHFreeStrengthRecipePolicy.isFreeStrength
                           ) == true {
                            blocks.removeAll()
                            manualDurationMinutes = nil
                            durationInputText = ""
                            title = tr("Strength workout", "Styrkeøkt")
                        }
                        let formatGroup = configuringStrengthFormat ? exerciseTargetGroupID : nil
                        addExerciseBlock(entry, toGroup: exerciseTargetGroupID)
                        if let formatGroup, blocks.contains(where: { $0.groupID == formatGroup }) {
                            studioVisiblePhases.insert(selectedPhase)
                        }
                        // The list stays open, so several can be added. One
                        // chosen for a format, or a whole free session, is all.
                        if configuringStrengthFormat || exerciseTargetGroupID != nil ||
                           entry.sourceIdentifier == ATHLTHFreeStrengthRecipePolicy.sourceSlug {
                            configuringStrengthFormat = false
                            showingExercisePicker = false
                        } else {
                            exercisesAddedInPicker += 1
                            persistWorkoutDraft()
                        }
                    })
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if exercisesAddedInPicker > 0 {
                            ATHLTHExercisesAddedBar(count: exercisesAddedInPicker) { showingExercisePicker = false }
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Close", "Lukk")) {
                                showingExercisePicker = false
                            }
                        }
                    }
                    }
                }
                .presentationSizing(wideLibraryPickerSizing)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
            }
            .sheet(isPresented: $showingRunningExercisePicker.keepingPresentedWhenInactive(scenePhase), onDismiss: {
                if scenePhase == .active || (studioFullscreenEditing && !studioActuallyBackgrounded) {
                    resumeRunningPickerAfterWake = false
                }
                persistWorkoutDraft()
            }) {
                if combinedCardioPicker || cardioPickerWalking != nil {
                    // Fit the larger, accessible choice cards without opening
                    // an unnecessarily empty full-screen picker for three choices.
                    let height: CGFloat = combinedCardioPicker ? 680 : 370
                    ATHLTHRunningExercisePickerView(
                        userID: session.profile.userID,
                        phase: selectedPhase,
                        walkingOnly: cardioPickerWalking ?? (initialActivity == .walking),
                        compact: true,
                        combinedCardio: combinedCardioPicker
                    ) { selected in
                        appendRunningExerciseBlocks(selected)
                        showingRunningExercisePicker = false
                    }
                    .frame(idealWidth: 440, idealHeight: height)
                    .presentationSizing(.fitted)
                    .presentationDetents(studioDynamicType.isAccessibilitySize
                        ? [.large] : [.height(height), .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
                } else {
                    NavigationStack {
                        ATHLTHRunningExercisePickerView(
                            userID: session.profile.userID,
                            phase: selectedPhase,
                            walkingOnly: initialActivity == .walking
                        ) { selected in
                            appendRunningExerciseBlocks(selected)
                            showingRunningExercisePicker = false
                        }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(tr("Close", "Lukk")) {
                                    showingRunningExercisePicker = false
                                }
                            }
                        }
                    }
                    .presentationSizing(wideLibraryPickerSizing)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
                }
            })
    }

    private var exerciseCountsInWorkout: [UUID: Int] {
        Dictionary(blocks.compactMap { block in
            block.kind == .exercise ? block.exerciseID.map { ($0, 1) } : nil
        }, uniquingKeysWith: +)
    }

    /// Keep one library session open while configuring a strength format.
    /// The footer reads and updates the actual group rather than a second
    /// temporary recipe, so the planner and live engine share the same rounds.
    private func formatExercisePicker(groupID: UUID, kind: WorkoutBlockGroupKind) -> some View {
        let members = blocks.filter { $0.groupID == groupID }
        let stations = members.filter { !$0.isRestOrActiveRecovery }
        let counts = Dictionary(grouping: stations.compactMap(\.exerciseID), by: { $0 })
            .mapValues { $0.count }
        return ExerciseLibraryView(
            source: nil,
            selectionTitle: kind.title,
            selectedExerciseCounts: counts,
            selectionActionTitle: tr("Add exercise", "Legg til øvelse"),
            selectionEnabled: kind.allowsAdditionalStations || stations.isEmpty,
            onSelect: { entry in
            guard kind.allowsAdditionalStations || !blocks.contains(where: { $0.groupID == groupID }) else { return }
            pendingNewGroupKind = kind
            let transition = blocks.first(where: { $0.groupID == groupID && !$0.isRestOrActiveRecovery })?.restBetweenSetsSeconds
            addExerciseBlock(entry, toGroup: groupID)
            if kind == .superset, let transition {
                studioActionSetStationTransition(groupID, Int(transition))
            }
            if kind != .amrap && kind != .dropSet {
                studioActionSetSupersetRounds(groupID, formatPickerRounds)
            }
            if kind.usesGroupClock {
                studioActionSetGroupClock(groupID, formatPickerClock)
            }
            if kind == .circuit {
                blocks = ATHLTHCircuitRoundRestPolicy.normalized(blocks)
            }
            studioVisiblePhases.insert(selectedPhase)
            persistWorkoutDraft()
        })
        .safeAreaInset(edge: .bottom, spacing: 0) {
            formatPickerFooter(groupID: groupID, kind: kind, members: members, stations: stations)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("Close", "Lukk")) { finishFormatPicker() }
            }
        }
        .confirmationDialog(
            tr("Replace drop-set exercise?", "Bytte øvelse i dropsettet?"),
            isPresented: $confirmingFormatExerciseChange,
            titleVisibility: .visible
        ) {
            Button(tr("Remove current stages", "Fjern nåværende vekttrinn"), role: .destructive) {
                blocks.removeAll { $0.groupID == groupID }
                pendingNewGroupKind = kind
                expandedBlockIndex = nil
                resequence()
                persistWorkoutDraft()
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr("The current stages and their targets will be removed.", "Nåværende vekttrinn og målene deres fjernes."))
        }
    }

    private func finishFormatPicker() {
        configuringStrengthFormat = false
        pendingNewGroupKind = nil
        showingExercisePicker = false
        persistWorkoutDraft()
    }

    private func formatPickerStationRow(
        _ station: WorkoutTemplateBlock, offset: Int, groupID: UUID,
        kind: WorkoutBlockGroupKind, stationCount: Int, vertical: Bool
    ) -> some View {
        HStack(spacing: vertical ? 10 : 5) {
            Text("\(offset + 1)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(minWidth: vertical ? 20 : 0)
            Text(kind == .dropSet
                 ? station.title + (station.repetitions.map { " · \($0) reps" } ?? "")
                 : station.title)
                .font(vertical ? .subheadline.weight(.medium) : .caption.weight(.medium))
                .lineLimit(vertical ? 2 : 1)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityLabel(station.title)
            if vertical { Spacer(minLength: 4) }
            if kind != .dropSet || stationCount > kind.minimumStrengthExercises {
                Button {
                    removeFormatPickerStation(station.editorDragID, groupID: groupID, kind: kind)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(width: vertical ? 44 : 30, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Remove ", "Fjern ") + station.title)
            }
        }
        .padding(.leading, 10)
        .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func formatPickerFooter(
        groupID: UUID, kind: WorkoutBlockGroupKind, members: [WorkoutTemplateBlock], stations: [WorkoutTemplateBlock]
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Label(
                    kind == .dropSet
                        ? "\(stations.count) " + tr("stages", "vekttrinn")
                        : "\(stations.count) " + tr("exercises", "øvelser"),
                    systemImage: "list.bullet"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 4)
                if kind != .amrap && kind != .dropSet {
                Menu {
                    ForEach(1...20, id: \.self) { count in
                        Button {
                            formatPickerRounds = count
                            studioActionSetSupersetRounds(groupID, count)
                            persistWorkoutDraft()
                        } label: {
                            if count == formatPickerRounds {
                                Label("\(count)", systemImage: "checkmark")
                            } else {
                                Text("\(count)")
                            }
                        }
                    }
                } label: {
                    Label(
                        "\(formatPickerRounds) " + (kind == .emom
                            ? tr("cycles", "sykluser") : tr("rounds", "runder")),
                        systemImage: "repeat"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(minHeight: 44)
                }
                .accessibilityLabel(tr("Change rounds", "Endre antall runder"))
                .accessibilityIdentifier("format-picker-rounds")
                }
                if kind.usesGroupClock {
                    formatClockMenu(groupID: groupID, kind: kind)
                }
            }

            if stations.isEmpty {
                Text(tr("Tap + to add stations", "Trykk + for å legge til øvelser"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if kind == .circuit {
                // Only three rows occupy the footer; retain the whole list
                // and scroll to the new station without moving the library.
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(stations.enumerated()), id: \.element.editorDragID) { offset, station in
                                formatPickerStationRow(station, offset: offset, groupID: groupID,
                                                       kind: kind, stationCount: stations.count, vertical: true)
                                    .frame(height: circuitStationRowHeight)
                                    .id(station.editorDragID)
                            }
                        }
                    }
                    .frame(height: CGFloat(min(stations.count, 3)) * circuitStationRowHeight +
                        CGFloat(max(0, min(stations.count, 3) - 1)) * 6)
                    .scrollDisabled(stations.count <= 3)
                    .onChange(of: stations.map(\.editorDragID), initial: true) { old, new in
                        guard let latest = new.last,
                              old == new || new.count > old.count else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(latest, anchor: .bottom)
                        }
                    }
                }
                .accessibilityIdentifier("format-picker-selected-stations")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(stations.enumerated()), id: \.element.editorDragID) { offset, station in
                            formatPickerStationRow(station, offset: offset, groupID: groupID,
                                                   kind: kind, stationCount: stations.count, vertical: false)
                        }
                    }
                }
                .accessibilityIdentifier("format-picker-selected-stations")
            }

            if !stations.isEmpty && stations.count < kind.minimumStrengthExercises {
                Text(tr("Add at least \(kind.minimumStrengthExercises) stations", "Legg til minst \(kind.minimumStrengthExercises) øvelser"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            HStack(spacing: 12) {
                if kind.canInsertRoundPause && !stations.isEmpty {
                    Menu {
                        ForEach(kind == .circuit ? [15, 30, 45, 60, 90, 120, 180] : [0, 15, 30, 45, 60, 90, 120, 180], id: \.self) { seconds in
                            Button {
                                setFormatPickerPause(seconds, groupID: groupID)
                            } label: {
                                Text(seconds == 0 ? tr("No rest", "Ingen pause") : "\(seconds) s")
                            }
                        }
                    } label: {
                        Label(
                            members.last(where: { $0.isRestOrActiveRecovery })?.durationSeconds.map {
                                tr("Rest ", "Pause ") + "\(Int($0)) s"
                            } ?? tr("No round rest", "Ingen rundepause"),
                            systemImage: "timer"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(minHeight: 44)
                    }
                    .accessibilityLabel(tr("Rest between rounds", "Pause mellom rundene"))
                    .accessibilityIdentifier("format-picker-rest")
                    if kind == .superset {
                    Menu {
                        ForEach([0, 10, 15, 30, 45, 60], id: \.self) { seconds in
                            Button("\(seconds) s") {
                                studioActionSetStationTransition(groupID, seconds)
                                persistWorkoutDraft()
                            }
                        }
                    } label: {
                        Label("\(Int(stations.first?.restBetweenSetsSeconds ?? 0)) s",
                              systemImage: "arrow.right.circle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(tr("Station transition", "Pause ved øvelsesbytte"))
                    }
                } else if kind == .dropSet && !stations.isEmpty {
                    Button(tr("Change exercise", "Bytt øvelse")) {
                        confirmingFormatExerciseChange = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                }
                Spacer(minLength: 4)
                Button {
                    finishFormatPicker()
                } label: {
                    Text(tr("Done", "Ferdig"))
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 90, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .accessibilityIdentifier("format-picker-done")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(ATHLTHPlanDesign.canvas)
        .overlay(alignment: .top) {
            ATHLTHPlanDesign.outline.frame(height: 1)
        }
    }

    private func formatClockMenu(groupID: UUID, kind: WorkoutBlockGroupKind) -> some View {
        let options = kind == .amrap ? [300, 480, 600, 720, 900, 1200, 1500, 1800] : [60, 90, 120, 180]
        return Menu {
            ForEach(options, id: \.self) { seconds in
                Button {
                    formatPickerClock = Double(seconds)
                    studioActionSetGroupClock(groupID, formatPickerClock)
                    persistWorkoutDraft()
                } label: {
                    let label = kind == .amrap ? "\(seconds / 60) min" : "\(seconds) s"
                    if formatPickerClock == Double(seconds) {
                        Label(label, systemImage: "checkmark")
                    } else { Text(label) }
                }
            }
        } label: {
            Label(kind == .amrap
                  ? "\(Int(formatPickerClock) / 60) min"
                  : "\(Int(formatPickerClock)) s",
                  systemImage: "timer")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(minHeight: 44)
        }
        .accessibilityLabel(kind == .amrap
                            ? tr("Time limit", "Tidsgrense")
                            : tr("Time per station", "Tid per stasjon"))
        .accessibilityIdentifier("format-picker-clock")
    }

    private func removeFormatPickerStation(_ stationID: UUID, groupID: UUID, kind: WorkoutBlockGroupKind) {
        blocks.removeAll { $0.groupID == groupID && $0.editorDragID == stationID }
        if !blocks.contains(where: { $0.groupID == groupID && !$0.isRestOrActiveRecovery }) {
            blocks.removeAll { $0.groupID == groupID }
            pendingNewGroupKind = kind
        }
        expandedBlockIndex = nil
        resequence()
        persistWorkoutDraft()
    }

    private func setFormatPickerPause(_ seconds: Int, groupID: UUID) {
        guard blocks.contains(where: { $0.groupID == groupID && !$0.isRestOrActiveRecovery })
        else { return }
        if let index = blocks.lastIndex(where: { $0.groupID == groupID && $0.isRestOrActiveRecovery }) {
            if seconds == 0 {
                blocks.remove(at: index)
                expandedBlockIndex = nil
                resequence()
            } else {
                blocks[index].durationSeconds = Double(seconds)
            }
        } else if seconds > 0 {
            addRestBlock(toGroup: groupID)
            if let index = blocks.lastIndex(where: { $0.groupID == groupID && $0.isRestOrActiveRecovery }) {
                blocks[index].durationSeconds = Double(seconds)
            }
        }
        persistWorkoutDraft()
    }

    // The step editor is created only when a step is selected. Erasing its
    // distinct NavigationStack prevents giant nested metadata types from
    // propagating into the root WorkoutTemplateBuilderView.
    private func studioStepEditorSheet(
        _ selection: ATHLTHWorkoutStudioStepEditorSelection
    ) -> AnyView {
        AnyView(
                NavigationStack {
                    ScrollView {
                        if let index = selection.index(in: blocks) {
                            VStack(alignment: .leading, spacing: 15) {
                                studioStepSummary(index)
                                ATHLTHStepExtrasSummary(blocks: blocks, target: .step(blocks[index].editorDragID))
                                blockDetails(index, summaryHeader: true)
                            }
                            .padding(18)
                            .onAppear {
                                // The selection always identifies an existing
                                // step; the editor receives live bindings so
                                // changes are reflected in the underlying plan.
                                guard let liveIndex = selection.index(in: blocks) else {
                                    return
                                }
                                let original = blocks[liveIndex]
                                let adapted = ATHLTHRunningLibraryExerciseAdapter.adapt(original)
                                // Existing personal copies may still contain
                                // the original English sentence as their title.
                                // Normalize only recognized imported source
                                // steps when they are explicitly opened.
                                let normalized = ATHLTHZonedLocalization
                                    .normalizeLegacyImportedStep(adapted)
                                if original != normalized {
                                    blocks[liveIndex] = normalized
                                }
                                updateRouteStepIfNeeded(original.editorDragID)
                            }
                        } else {
                            ContentUnavailableView(
                                tr("Step unavailable", "Deløkten er ikke tilgjengelig"),
                                systemImage: "exclamationmark.triangle",
                                description: Text(tr(
                                    "Return to the workout and select the step again.",
                                    "Gå tilbake til økten og velg deløkten på nytt."
                                ))
                            )
                        }
                    }
                    .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                    .navigationTitle(tr("Edit step", "Rediger deløkt"))
                    .navigationBarTitleDisplayMode(.inline)
                    .modifier(ATHLTHStepExtrasAccess(
                        blocks: $blocks,
                        target: .step(selection.index(in: blocks).map { blocks[$0].editorDragID } ?? selection.id)
                    ))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done", "Ferdig")) {
                                resumeAuxiliarySheetAfterWake = nil
                                studioStepEditorSelection = nil
                                persistWorkoutDraft()
                            }
                        }
                    }
                }
                .presentationSizing(wideLibraryPickerSizing)
                .presentationDetents(ATHLTHDeviceRole.isIPad ? [.fraction(0.95)] : [.large])
                .presentationDragIndicator(.visible)
        )
    }

    /// Simple planning replaces the old stacked Basic action card.
    /// Every action edits the same canonical recipe and draft as Advanced.
    private var simplePlannedWorkoutComposer: some View {
        VStack(alignment: .leading, spacing: 13) {
            if studioPanelCount == 1 { studioPlanHeader }
            overviewWeather
            if blocks.isEmpty && workbenchHistory.hasAvailableAction { workbenchHistoryBar }

            // The selected exercise is the primary content, not an option
            // buried beneath the activity and library add actions.
            if !blocks.isEmpty {
                basicWorkoutContents
                // Read-only local estimates never enter the shared recipe.
                if !editorDestination.isShared {
                    ATHLTHWorkoutPersonalReferenceCard(blocks: blocks)
                }
            }
            Text(tr("Make it yours", "Gjør økten til din"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)

            ATHLTHEvenGrid(minimumWidth: studioDynamicType.isAccessibilitySize ? 280 : 145) {
                // Run, walk, treadmill and incline always come from the library.
                if offersCombinedCardio {
                    basicAddAction(title: tr("Running and walking", "Løping og gå"),
                        detail: tr("Normal, treadmill and incline", "Normal, tredemølle og stigning"),
                        symbol: "figure.run", emphasized: true) {
                        selectedPhase = .main
                        cardioPickerWalking = nil
                        combinedCardioPicker = true
                        showingRunningExercisePicker = true
                        persistWorkoutDraft()
                    }
                    .accessibilityIdentifier("athlth-basic-cardio")
                }
                if initialActivity == nil {
                    basicAddAction(title: tr("Strength training", "Styrketrening"),
                        detail: tr("Train without a fixed program", "Tren uten fast program"),
                        symbol: "dumbbell", emphasized: false) {
                        studioActionAddFreeStrength(.main)
                        persistWorkoutDraft()
                    }
                    .accessibilityIdentifier("athlth-basic-add-free-strength")
                }
                // Walking uses the library choices above, never a loose step.
                if let activity = initialActivity, activity != .walking,
                   ATHLTHBasicWorkoutQuickStepPolicy.makeStep(
                       for: activity
                   ) != nil {
                    basicAddAction(
                        title: tr("Add activity", "Legg til aktivitet"),
                        detail: tr(
                            "Add another \(activity.title.lowercased()) step in one tap",
                            "Legg til \(activity.title.lowercased()) med ett trykk"
                        ),
                        symbol: activity.symbol,
                        emphasized: true
                    ) {
                        guard let step =
                            ATHLTHBasicWorkoutQuickStepPolicy.makeStep(
                                for: activity
                            ) else { return }
                        selectedPhase = .main
                        studioVisiblePhases.insert(.main)
                        insertBlock(step, toGroup: nil)
                        persistWorkoutDraft()
                    }
                    .accessibilityIdentifier("athlth-basic-add-activity")
                } else {
                    basicAddAction(
                        title: tr("Add exercise", "Legg til øvelse"),
                        detail: tr("Exercise library",
                                   "Øvelsesbibliotek"),
                        symbol: "plus.circle",
                        emphasized: true
                    ) {
                        selectedPhase = .main
                        studioVisiblePhases.insert(.main)
                        openExercisePicker()
                    }
                    .accessibilityIdentifier("athlth-basic-add-exercise")
                }

                basicAddAction(
                    title: tr("Add workout", "Legg til treningsøkt"),
                    detail: tr("Ready-made workouts",
                               "Ferdige treningsøkter"),
                    symbol: "books.vertical",
                    emphasized: false
                ) {
                    studioActionAddWorkout(.main)
                }
                .accessibilityIdentifier("athlth-basic-add-workout")

                if ATHLTHStudioContentPolicy.usesActivityActions(initialActivity) {
                    basicAddAction(title: tr("Format", "Format"),
                        detail: tr("Intervals, circuits and more", "Intervall, sirkel m.m."),
                        symbol: "square.stack.3d.up", emphasized: false) {
                        selectedPhase = .main
                        addingOtherRunningContent = false
                        blockPickerPage = .formats
                        showingBlockPicker = true
                    }
                    .accessibilityIdentifier("athlth-basic-add-training-forms")
                }
                if initialActivity == nil || (basicRouteEligible && !basicShowsGearInsteadOfRoute) {
                    basicRouteAction(inline: true)
                }
                basicAddAction(
                    title: tr("Training place", "Treningssted"),
                    detail: tr("Address, gym or sports hall", "Adresse, treningssenter eller hall"),
                    symbol: "mappin.and.ellipse",
                    emphasized: false,
                    selected: showsTrainingPlace
                ) {
                    showsTrainingPlace = true
                    persistWorkoutDraft()
                }
                .accessibilityIdentifier("athlth-basic-training-place")

                if initialActivity == .strength && blocks.isEmpty && quickStartFooter == nil {
                    Button {
                        // Only a genuinely empty strength recipe can become
                        // a free 45-minute session without confirmation.
                        applyBasicQuickActivity("strength")
                    } label: {
                        Label(
                            tr("Or start free strength training",
                               "Eller velg fri styrketrening"),
                            systemImage: "stopwatch"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-basic-free-strength-45min")
                }
            }
            trainingPlaceSection
            inlineFriendPlanSection
        }
    }

    private func openInlineFriendPlan() {
        guard showsInlineFriendPlanning, session.signedIn else { return }
        inlineFriendPlan.isVisible = true
        persistWorkoutDraft()
    }

    @ViewBuilder
    private var inlineFriendPlanSection: some View {
        if inlineFriendPlan.isVisible, showsInlineFriendPlanning, session.signedIn {
            ATHLTHPlanSurface {
                VStack(alignment: .leading, spacing: 12) {
                    WorkoutFriendPicker(
                        selectedFriendIDs: Binding(
                            get: { inlineFriendPlan.friendIDs },
                            set: { ids in
                                var selection = ids
                                if let requiredInitialFriendID { selection.insert(requiredInitialFriendID) }
                                if selection != inlineFriendPlan.friendIDs {
                                    inlineFriendPlan.id = UUID()
                                }
                                inlineFriendPlan.friendIDs = selection
                                if selection.isEmpty { inlineFriendPlan.meetingPoint = nil }
                                persistWorkoutDraft()
                            }
                        ),
                        maximumPartners: ATHLTHInlineWorkoutFriendPlan.maximumFriends,
                        invitationTitle: tr("Train with friends", "Tren med venner"),
                        mutualOnly: true,
                        initiallyExpanded: requiredInitialFriendID == nil,
                        editOnly: requiredInitialFriendID != nil,
                        requiredFriendID: requiredInitialFriendID
                    )
                    if inlineFriendPlan.hasFriends {
                        Divider()
                        WorkoutSocialModePicker(mode: Binding(
                            get: { inlineFriendPlan.physicalMeetup ? .physical : .remote },
                            set: { mode in
                                inlineFriendPlan.physicalMeetup = mode == .physical
                                if !inlineFriendPlan.physicalMeetup { inlineFriendPlan.meetingPoint = nil }
                                persistWorkoutDraft()
                            }
                        ))
                        if inlineFriendPlan.physicalMeetup {
                            Button {
                                selectedWorkoutExtra = .friendMeetingPoint
                            } label: {
                                HStack {
                                    Image(systemName: "mappin.and.ellipse")
                                    Text(inlineFriendPlan.meetingPoint?.name ?? tr("Choose training place", "Velg treningssted"))
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(studioInk)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("athlth-inline-friend-meeting-place")
                            if inlineFriendPlan.meetingPoint != nil {
                                Button(tr("Remove place", "Fjern sted")) {
                                    inlineFriendPlan.meetingPoint = nil
                                    persistWorkoutDraft()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(studioAccent)
                            }
                        }
                    }
                }
            }
            .accessibilityIdentifier("athlth-inline-workout-friend-plan")
        }
    }

    @ViewBuilder
    private var builderTrainingPlace: some View {
        if studioAdvanced {
            if !showsTrainingPlace {
                basicAddAction(
                    title: tr("Training place", "Treningssted"),
                    detail: tr("Address, gym or sports hall", "Adresse, treningssenter eller hall"),
                    symbol: "mappin.and.ellipse",
                    emphasized: false
                ) {
                    showsTrainingPlace = true
                    persistWorkoutDraft()
                }
                .accessibilityIdentifier("athlth-builder-training-place")
            }
            trainingPlaceSection
        }
    }

    @ViewBuilder
    private var trainingPlaceSection: some View {
        if showsTrainingPlace {
            ATHLTHPlanSurface {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        selectedWorkoutExtra = .trainingPlace
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "mappin.and.ellipse")
                                .foregroundStyle(studioAccent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("Training place", "Treningssted"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                Text(overviewTrainingPlace?.name ?? tr("Choose an address or place", "Velg adresse eller sted"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(studioInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(studioAccent)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-inline-training-place")
                    if let point = overviewTrainingPlace {
                        if let detail = point.instructions, !detail.isEmpty {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        if buildingTripWarmup {
                            ProgressView(tr("Finding the way there…", "Finner veien dit…"))
                                .font(.caption)
                        } else if tripWarmupRouteID != nil {
                            if let trainingPlaceNotice {
                                Text(trainingPlaceNotice)
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button(tr("Remove the warm-up", "Fjern oppvarmingen")) {
                                trainingPlaceNotice = nil
                                removeTripWarmup()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(studioAccent)
                            .frame(minHeight: 32)
                        } else {
                            Button {
                                choosingTripOrigin.toggle()
                            } label: {
                                Label(
                                    tr("Add the trip as warm-up", "Legg reisen til som oppvarming"),
                                    systemImage: "figure.walk"
                                )
                                .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(studioAccent)
                            .frame(minHeight: 32)
                            .accessibilityIdentifier("athlth-training-place-warmup")
                            if choosingTripOrigin {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tr("Where do you start?", "Hvor starter du?"))
                                        .font(.caption2)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    Button(tr("Where I am now", "Der jeg er nå")) {
                                        choosingTripOrigin = false
                                        Task { await buildTripWarmup(to: point, chosenOrigin: nil) }
                                    }
                                    .buttonStyle(.plain)
                                    .font(.caption.weight(.semibold))
                                    .frame(minHeight: 32)
                                    Button(tr("Another place", "Et annet sted")) {
                                        showingTripOriginPicker = true
                                    }
                                    .buttonStyle(.plain)
                                    .font(.caption.weight(.semibold))
                                    .frame(minHeight: 32)
                                }
                                .foregroundStyle(studioAccent)
                            }
                            if let trainingPlaceNotice {
                                Text(trainingPlaceNotice)
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button {
                            guard let url = ATHLTHTripRouteBuilder.mapsURL(
                                latitude: point.latitude, longitude: point.longitude,
                                fromLatitude: tripOriginLatitude, fromLongitude: tripOriginLongitude
                            ) else { return }
                            UIApplication.shared.open(url)
                        } label: {
                            Label(tr("Open the walk in Maps", "Åpne gåturen i Kart"), systemImage: "arrow.triangle.turn.up.right.diamond")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(studioAccent)
                        .frame(minHeight: 32)
                        .accessibilityIdentifier("athlth-training-place-maps")
                    }
                    Button(tr("Remove place", "Fjern sted")) {
                        applyTrainingPlace(nil)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(studioAccent)
                    .frame(minHeight: 32)
                }
            }
            .accessibilityIdentifier("athlth-training-place-line")
            .sheet(isPresented: $showingTripOriginPicker) {
                ATHLTHCompetitionMeetingPointPicker(
                    settings: .constant(.init()),
                    onSaveSharedPoint: { origin in
                        guard let origin else {
                            return tr("Choose where you start.", "Velg hvor du starter.")
                        }
                        guard let destination = overviewTrainingPlace else {
                            return tr("Choose the training place first.", "Velg treningsstedet først.")
                        }
                        choosingTripOrigin = false
                        let start = CLLocationCoordinate2D(latitude: origin.latitude, longitude: origin.longitude)
                        Task { await buildTripWarmup(to: destination, chosenOrigin: start) }
                        return nil
                    },
                    confirmsNearbySelection: true,
                    screenTitle: tr("Where do you start?", "Hvor starter du?"),
                    removalTitle: tr("Clear start", "Tøm startsted")
                )
            }
        }
    }

    private var basicHasStandaloneGear: Bool {
        basicShowsGearInsteadOfRoute ||
            (!compactPlanWorkoutSettings && quickStartFooter == nil) ||
            (quickStartFooter != nil && !blocks.isEmpty)
    }

    private var basicRouteEligible: Bool {
        initialActivity == nil || initialActivity == .walking || initialActivity == .running ||
            hasWalking || hasActualRunning
    }

    private var basicShowsGearInsteadOfRoute: Bool {
        initialActivity == .running && activeRouteID == nil &&
            !blocks.isEmpty && !isBasicFreeRunningSelected
    }

    private func basicRouteAction(inline: Bool) -> some View {
        Group {
            if inline {
                basicAddAction(
                    title: tr("Routes", "Ruter"),
                    detail: tr("Find or create your own route", "Finn eller lag din egen rute"),
                    symbol: "map",
                    emphasized: false
                ) {
                    selectedPhase = .main
                    studioRoutePhase = .main
                    showingStudioRoutePicker = true
                }
            } else {
                Button {
                    selectedPhase = .main
                    studioRoutePhase = .main
                    showingStudioRoutePicker = true
                } label: {
                    Label(tr("Choose route", "Velg rute"), systemImage: "map")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHPlanDesign.accentInk)
            }
        }
        .accessibilityIdentifier("athlth-basic-workout-route")
    }

    private var offersCombinedCardio: Bool {
        switch initialActivity {
        case nil, .running, .walking, .custom: return true
        default: return false
        }
    }

    private var isBasicFreeRunningSelected: Bool {
        initialActivity == .running &&
            studioBasicRunMode == .free &&
            (blocks.isEmpty || ATHLTHBasicFreeRunPolicy.isFreeRunning(blocks))
    }

    private func basicAddAction(
        title: String,
        detail: String,
        symbol: String,
        emphasized: Bool,
        selected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 34, height: 34)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityHidden(true)
                    Spacer(minLength: 4)
                    Image(systemName: selected ? "checkmark.circle.fill" : "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk.opacity(0.85))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 106, alignment: .topLeading)
            .background {
                // Shadow the plain shape, not every label and symbol on it.
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ATHLTHPlanDesign.surface)
                    .shadow(color: ATHLTHTheme.accentDeep.opacity(0.035), radius: 3, x: 0, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        selected ? ATHLTHPlanDesign.accent : ATHLTHPlanDesign.outline.opacity(emphasized ? 0.9 : 0.65),
                        lineWidth: selected ? 1.3 : 0.8
                    )
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(ATHLTHOverviewActionPressStyle())
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Flat Simple cards, with canonical phases retained in the source.
    /// No alternate recipe or automatic switch to Advanced.
    private var basicWorkoutContents: some View {
        let key = ATHLTHBasicFormatProjection.CacheKey(blocks: blocks)
        let items = overviewMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("WorkoutOverviewProjection")
            defer { ATHLTHPerformance.end("WorkoutOverviewProjection", id: signpost) }
            return ATHLTHBasicFormatProjection.items(for: key.blocks)
        }
        let visibleCount = basicContentsExpanded ? items.count : min(6, items.count)
        let hasOtherPhase = blocks.contains { $0.resolvedPhase != .main } ||
            studioVisiblePhases.contains(where: { $0 != .main })
        return LazyVStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(tr("Workout", "Treningsøkt"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 4)
                workbenchHistoryBar
                    .fixedSize(horizontal: true, vertical: false)
            }

            ForEach(Array(items.prefix(visibleCount).enumerated()), id: \.element.stableID) { offset, item in
                // A single adjacent comparison replaces a scan of all rows.
                if let phase = blocks.indices.contains(item.id) ? blocks[item.id].resolvedPhase : nil,
                   offset == 0 || blocks[items[offset - 1].id].resolvedPhase != phase {
                    let previous = offset > 0 ? blocks[items[offset - 1].id].resolvedPhase : nil
                    ForEach(overviewEmptyPhases(between: previous, and: phase)) { emptyPhase in
                        overviewPhaseDropHeading(emptyPhase)
                    }
                    if phase != .main || hasOtherPhase { overviewPhaseDropHeading(phase) }
                }
                if blocks.indices.contains(item.id),
                   let group = blocks[item.id].groupID,
                   let kind = blocks[item.id].groupKind {
                    overviewDraggable(group) {
                        basicFormatCard(group, kind: kind, item: item)
                    }
                } else {
                let portion = Array(blocks.dropFirst(item.id)
                    .prefix(item.representedSteps))
                let metrics = overviewRowMetrics(portion)
                // One exercise with its own pause is still that exercise:
                // it keeps its artwork and menu.
                let hasOwnPause = portion.count == 2 &&
                    portion[0].groupID == nil && !portion[0].isRestOrActiveRecovery &&
                    (portion[0].kind == .run || portion[0].kind == .exercise) &&
                    portion[1].isRestOrActiveRecovery
                let single: WorkoutTemplateBlock? = portion.count == 1 || hasOwnPause ? portion.first : nil
                let followedByPause = hasOwnPause ||
                    (blocks.indices.contains(item.id + 1) && blocks[item.id + 1].isRestOrActiveRecovery)
                let isFourByFour = metrics.isFourByFour
                let displayName = isFourByFour
                    ? tr("4 × 4 intervals", "4 × 4 intervaller")
                    : item.title
                let effortZones = metrics.effortZones
                let seconds = metrics.seconds
                let reorderID: UUID? = portion.first.flatMap { first in
                    if let group = first.groupID, blocks.firstIndex(where: { $0.groupID == group }) == item.id,
                       portion.count == blocks.filter({ $0.groupID == group }).count { return group }
                    return (portion.count == 1 || hasOwnPause) && canReorderOverviewStep(first) ? first.editorDragID : nil
                }
                overviewDraggable(reorderID) {
                HStack(spacing: 5) {
                    if let first = single,
                       first.kind == .run || first.kind == .exercise {
                        VStack(spacing: 0) {
                            overviewEnvironmentIcon(first)
                            if let reorderID { overviewSectionReorderHandle(reorderID) }
                        }
                        .frame(width: 32, alignment: .center)
                    } else if let reorderID {
                        overviewSectionReorderHandle(reorderID)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                    Button {
                        if let first = portion.first {
                            openStudioStepEditor(blockID: first.editorDragID)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if let first = single {
                                blockArtwork(first, size: ATHLTHWorkoutCompactRowMetrics.artworkSize).accessibilityHidden(true)
                            } else {
                                Image(systemName: isFourByFour ? "figure.run" : item.symbol)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                    .frame(width: ATHLTHWorkoutCompactRowMetrics.artworkSize, height: ATHLTHWorkoutCompactRowMetrics.artworkSize)
                                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 13))
                                    .accessibilityHidden(true)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(displayName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                    .lineLimit(2)
                                let routeStep = portion.count == 1 && (portion.first?.routeID != nil || routeForRunBlock(item.id) != nil)
                                let detail = routeStep ? portion.first?.distanceMeters.map {
                                    ($0 / 1_000).formatted(.number.precision(.fractionLength(1))) + " km"
                                } ?? "" : item.detail
                                // A fixed timed run already has its duration in the
                                // target line. Do not repeat "10 min · ~10 min".
                                let fixedTimedMovement = portion.count == 1 &&
                                    portion.first?.kind == .run &&
                                    portion.first?.durationSeconds != nil &&
                                    portion.first?.distanceMeters == nil &&
                                    portion.first?.groupID == nil &&
                                    !detail.isEmpty
                                // With its own pause the line already says
                                // both lengths; no total or zone after it.
                                let time = seconds.flatMap { value in
                                    value > 0 && !fixedTimedMovement && !hasOwnPause
                                        ? "~" + ATHLTHWorkoutDurationEstimator.conciseDuration(value) : nil
                                }
                                let zone = (hasOwnPause ? nil : effortZones).map { range in
                                    let prefix = ATHLTHLocalization.isNorwegian ? "S" : "Z"
                                    return range.lowerBound == range.upperBound
                                        ? "\(prefix)\(range.lowerBound)"
                                        : "\(prefix)\(range.lowerBound)–\(prefix)\(range.upperBound)"
                                }
                                let metadata = ([detail.isEmpty ? nil : detail, time, zone] as [String?])
                                    .compactMap { $0 }.joined(separator: " · ")
                                if !metadata.isEmpty {
                                    Text(metadata)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                        .lineLimit(studioDynamicType.isAccessibilitySize ? nil : 1)
                                        .minimumScaleFactor(0.8)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-basic-selected-exercise")
                    .accessibilityHint(tr("Edit workout targets", "Rediger øktmål"))
                    if let first = single {
                        overviewLastWeight(first, leading: ATHLTHWorkoutCompactRowMetrics.artworkSize + 8)
                    }
                    }
                    if let first = single {
                        VStack(spacing: 0) {
                        Menu {
                            if supportsCompatibleReplacement(first) {
                                Button { selectedExerciseReplacement = first } label: { Label(tr("Find alternatives", "Finn alternativer"), systemImage: "arrow.left.arrow.right") }
                            }
                            if first.exerciseID != nil || first.exerciseSlug != nil {
                                Button { overviewExerciseTargetIDs = [first.editorDragID]; selectedExerciseInfo = first } label: { Label(tr("About the exercise", "Om øvelsen"), systemImage: "info.circle") }
                            }
                            if !followedByPause && first.groupID == nil && !first.isRestOrActiveRecovery &&
                                (first.kind == .run || first.kind == .exercise) {
                                Button { studioActionAddPause(after: first.editorDragID, active: false) } label: {
                                    Label(tr("Add pause", "Legg til pause"), systemImage: "pause.circle")
                                }
                                Button { studioActionAddPause(after: first.editorDragID, active: true) } label: {
                                    Label(tr("Add active pause", "Legg til aktiv pause"), systemImage: "figure.walk")
                                }
                            }
                            if !hasOwnPause && first.groupID == nil && first.compoundExerciseID == nil && first.assessmentMethod == nil && !first.isRestOrActiveRecovery && (first.kind == .run || first.kind == .exercise) {
                                Button { studioActionDuplicate(first.editorDragID) } label: { Label(tr("Duplicate", "Dupliser"), systemImage: "plus.square.on.square") }
                            }
                            if first.groupID == nil {
                                overviewMoveMenu(first, withPause: hasOwnPause, position: offset, items: items)
                            }
                            Button(role: .destructive) { removeBasicContent(startingAt: item.id, representedSteps: item.representedSteps) } label: { Label(tr("Remove", "Fjern"), systemImage: "trash") }
                            if followedByPause && !first.isRestOrActiveRecovery &&
                                blocks.indices.contains(item.id + 1) {
                                let pauseID = blocks[item.id + 1].editorDragID
                                // Last in the menu: straight to the pause card.
                                Button { openStudioStepEditor(blockID: pauseID) } label: {
                                    Label(tr("Pause menu", "Pausemeny"), systemImage: "pause.circle")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(ATHLTHTrainDesign.bronze)
                                .frame(minWidth: 40, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .menuOrder(.fixed)
                        .accessibilityLabel(tr("Options", "Valg") + ": " + displayName)
                        }
                    } else {
                        overviewStepsMenu(item, name: displayName)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .frame(minHeight: ATHLTHWorkoutCompactRowMetrics.height)
                .background(ATHLTHPlanDesign.selectedSurface.opacity(0.65),
                            in: RoundedRectangle(cornerRadius: 17))
                .overlay {
                    if let selected = inlineStudioStepID, portion.contains(where: { $0.editorDragID == selected }) {
                        RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(studioAccent, lineWidth: 1.5)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityElement(children: .contain)
                }
                }
            }
            // Keep empty categories in their canonical position, not all
            // at the end of the timeline. They remain valid drop destinations.
            ForEach(overviewEmptyPhases(
                between: items.prefix(visibleCount).last.flatMap { item in
                    blocks.indices.contains(item.id) ? blocks[item.id].resolvedPhase : nil
                }, and: nil
            )) { phase in
                overviewPhaseDropHeading(phase)
            }
            if items.count > 6 {
                Button {
                    basicContentsExpanded.toggle()
                } label: {
                    Text(basicContentsExpanded
                         ? tr("Show less", "Vis færre")
                         : tr("Show all", "Vis alle") + " (\(items.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .athlthPlanCard(radius: 20)
        .coordinateSpace(name: "athlthOverviewCardDrag")
        .background {
            ATHLTHGripReorderRecognizer(enabled: true,
                canBegin: { overviewLiveDrag.containsGrip(at: $0) },
                onMove: { start, point in updateOverviewLiveReorder(start: start, point: point) },
                onFinish: finishOverviewLiveReorder,
                onCancel: cancelOverviewLiveReorder)
        }
        .onDisappear { cancelOverviewLiveReorder() }
        .accessibilityIdentifier("athlth-basic-workout-contents")
    }

    private func basicFormatCard(_ group: UUID, kind: WorkoutBlockGroupKind, item: ATHLTHBasicFormatProjection.Item) -> some View {
        let start = item.id
        let count = item.representedSteps
        let members = Array(blocks.dropFirst(start).prefix(count))
        let expanded = expandedBasicFormats.contains(group)
        // Same measurements, type and single subtitle as an ordinary exercise row.
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                VStack(spacing: 0) {
                    if kind == .intervals,
                       let effort = members.first(where: { $0.kind == .run && !$0.isActiveRecovery }) {
                        overviewEnvironmentIcon(effort, appliesTo: members.filter { $0.kind == .run }.map(\.editorDragID))
                    }
                    overviewSectionReorderHandle(group)
                }
                .frame(width: 32, alignment: .center)
                Button {
                    if kind == .intervals {
                        basicFormatSelection = BasicFormatSelection(id: group)
                    } else {
                        toggleBasicFormat(group)
                    }
                } label: {
                    HStack(spacing: 8) {
                        ATHLTHWorkoutFormatArtwork(kind: kind, size: ATHLTHWorkoutCompactRowMetrics.artworkSize)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(studioDynamicType.isAccessibilitySize ? 2 : 1)
                            Text(item.formatSubtitle(kind))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .lineLimit(studioDynamicType.isAccessibilitySize ? nil : 1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(kind == .intervals
                    ? "athlth-basic-interval-settings" : "athlth-basic-format-title-" + kind.rawValue)
                HStack(spacing: 0) {
                    Button {
                        toggleBasicFormat(group)
                    } label: {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .frame(width: 28, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((expanded ? tr("Collapse", "Skjul") : tr("Expand", "Vis")) + " " + item.title)
                    .accessibilityValue(expanded ? tr("Expanded", "Åpent") : tr("Collapsed", "Lukket"))
                    .accessibilityIdentifier("athlth-basic-format-" + kind.rawValue)
                    basicFormatOptions(group, kind: kind, start: start, count: count, members: members)
                }
            }
            if expanded {
                basicExpandedFormatContent(group, kind: kind, members: members)
                    .padding(.horizontal, 3)
            }
        }
        .padding(.horizontal, 9)
        .padding(.top, 3)
        .padding(.bottom, expanded ? 10 : 3)
        .frame(minHeight: ATHLTHWorkoutCompactRowMetrics.height)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 17))
    }

    private func toggleBasicFormat(_ group: UUID) {
        withAnimation(.easeInOut(duration: 0.18)) {
            if expandedBasicFormats.contains(group) { expandedBasicFormats.remove(group) }
            else { expandedBasicFormats.insert(group) }
        }
    }

    /// Swap the movement of every effort. Durations and targets stay, and
    /// active recoveries only follow between treadmill and outdoors.
    private func replaceIntervalActivity(_ group: UUID, with choice: ATHLTHIntervalCardioExercise) {
        let entries = exerciseLibrary.selectableExercises
        var updated = blocks
        for index in updated.indices where updated[index].groupID == group && updated[index].kind == .run {
            let current = ATHLTHIntervalCardioExercise(block: updated[index])
            if !updated[index].isActiveRecovery {
                if current != choice { updated[index] = choice.applying(to: updated[index], entries: entries) }
            } else if current.treadmill != choice.treadmill {
                updated[index] = ATHLTHIntervalCardioExercise(walking: current.walking, treadmill: choice.treadmill)
                    .applying(to: updated[index], entries: entries)
            }
        }
        guard updated != blocks else { return }
        blocks = updated
        persistWorkoutDraft()
    }

    private func basicFormatOptions(
        _ group: UUID, kind: WorkoutBlockGroupKind, start: Int, count: Int,
        members: [WorkoutTemplateBlock]
    ) -> some View {
        Menu {
            Button {
                basicFormatSelection = BasicFormatSelection(id: group)
            } label: {
                Label(tr("Format settings", "Formatinnstillinger"), systemImage: "slider.horizontal.3")
            }
            if kind == .intervals,
               let effort = members.first(where: { $0.kind == .run && !$0.isActiveRecovery }) {
                Menu {
                    let current = ATHLTHIntervalCardioExercise(block: effort)
                    ForEach(ATHLTHIntervalCardioExercise.allCases, id: \.self) { choice in
                        Button {
                            replaceIntervalActivity(group, with: choice)
                        } label: {
                            Label(choice.title, systemImage: choice == current
                                ? "checkmark" : choice.cardioChoice.symbol(walking: choice.walking))
                        }
                    }
                } label: {
                    Label(tr("Find alternatives", "Finn alternativer"), systemImage: "arrow.left.arrow.right")
                }
                Button {
                    let linked = ATHLTHIntervalCardioExercise.addingMissingReference(effort)
                    overviewExerciseTargetIDs = [effort.editorDragID]
                    selectedExerciseInfo = linked
                } label: {
                    Label(tr("About the exercise", "Om øvelsen"), systemImage: "info.circle")
                }
            }
            if kind.isStrengthGroup, let first = members.first, mayInsertStrengthModes {
                Button {
                    studioActionAddExerciseToSuperset(first.resolvedPhase, group)
                    persistWorkoutDraft()
                } label: {
                    Label(tr("Add exercise", "Legg til øvelse"), systemImage: "plus")
                }
            }
            if let first = members.first {
                Menu {
                    ForEach(WorkoutPhaseKind.allCases.filter { $0 != .recovery && $0 != first.resolvedPhase }) { phase in
                        Button {
                            let moved = ATHLTHStudioBlockReorder.movingOverviewSection(
                                group, to: phase, over: nil, in: blocks
                            )
                            guard moved != blocks else { return }
                            withAnimation(.easeInOut(duration: 0.18)) {
                                blocks = moved
                                studioVisiblePhases.insert(phase)
                                expandedBlockIndex = nil
                                resequence()
                            }
                            persistWorkoutDraft()
                        } label: {
                            Label(phase.title, systemImage: phase.symbol)
                        }
                    }
                } label: {
                    Label(tr("Move to workout section", "Flytt til øktdel"), systemImage: "arrow.up.arrow.down")
                }
            }
            Divider()
            Button(role: .destructive) {
                removeBasicContent(startingAt: start, representedSteps: count)
                expandedBasicFormats.remove(group)
            } label: {
                Label(tr("Remove", "Fjern") + " " + kind.title.lowercased(), systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(minWidth: 40, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Format options", "Formatvalg") + ": " + kind.title)
        .accessibilityIdentifier("athlth-basic-format-options-" + kind.rawValue)
    }

    private func overviewIntervalIndex(_ members: [WorkoutTemplateBlock]) -> ATHLTHStudioPhaseRenderRows.GroupIndex {
        let key = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: members, visiblePhases: [], phase: .main,
            expanded: true, walking: initialActivity == .walking
        )
        return overviewIntervalMemo.value(for: key) {
            ATHLTHStudioPhaseRenderRows.GroupIndex(members)
        }
    }

    @ViewBuilder
    private func basicExpandedFormatContent(_ group: UUID, kind: WorkoutBlockGroupKind, members: [WorkoutTemplateBlock]) -> some View {
        if kind == .intervals {
            let index = overviewIntervalIndex(members)
            if let compact = index.compactInterval(group) {
            Divider()
            ATHLTHCompactIntervalRows(
                compact: compact,
                onEffort: {
                    basicFormatSelection = BasicFormatSelection(id: group, scopedRecovery: false)
                },
                onRecovery: {
                    basicFormatSelection = BasicFormatSelection(id: group, scopedRecovery: true)
                },
                flowAnnotation: index.intervalSummary(group).flatMap {
                    ATHLTHStudioPhaseRenderRows.FlowAnnotation.interval(efforts: $0.rounds)
                },
                showsPosition: false,
                showsLibraryExercises: true
            )
            } else {
                basicDetailedFormatContent(group, kind: kind, members: members)
            }
        } else {
            basicDetailedFormatContent(group, kind: kind, members: members)
        }
    }

    @ViewBuilder
    private func basicDetailedFormatContent(_ group: UUID, kind: WorkoutBlockGroupKind, members: [WorkoutTemplateBlock]) -> some View {
        Divider()
        HStack(spacing: 8) {
            if kind == .circuit || kind == .superset || kind == .emom {
                let rounds = members.first?.groupRounds ?? 1
                Menu {
                    ForEach(1...20, id: \.self) { count in
                        Button {
                            studioActionSetSupersetRounds(group, count)
                            scheduleWorkoutDraftCheckpoint()
                        } label: {
                            if count == rounds { Label("\(count)", systemImage: "checkmark") }
                            else { Text("\(count)") }
                        }
                    }
                } label: {
                    Label("\(rounds) " + (kind == .emom ? tr("cycles", "sykluser") : tr("rounds", "runder")), systemImage: "repeat")
                        .font(.caption.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
            Button {
                basicFormatSelection = BasicFormatSelection(id: group)
            } label: {
                Label(tr("Format settings", "Formatinnstillinger"), systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(ATHLTHTrainDesign.bronze)
        .frame(minHeight: 36)
        if kind.isStrengthGroup {
            Text(ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(kind: kind, members: members))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        } else if let interval = ATHLTHIntervalRecipeEditing.summary(for: group, in: blocks) {
            Text(ATHLTHStudioPhaseRenderRows.GroupExplanation.interval(interval))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        let stations = members.filter { $0.kind == .exercise && !$0.isRestOrActiveRecovery }
        let stationIndices = Dictionary(stations.enumerated().map { ($0.element.editorDragID, $0.offset) },
                                        uniquingKeysWith: { first, _ in first })
        LazyVStack(alignment: .leading, spacing: 9) {
            ForEach(Array(members.enumerated()), id: \.element.editorDragID) { index, member in
                if !member.isRestOrActiveRecovery || !kind.canInsertRoundPause ||
                    index != members.count - 1 || (members.first?.groupRounds ?? 1) > 1 {
                    basicExpandedFormatRow(member, kind: kind,
                        roundPause: kind.canInsertRoundPause && index == members.count - 1 && member.isRestOrActiveRecovery,
                        stations: stations, stationIndex: stationIndices[member.editorDragID])
                }
            }
        }
    }

    private func basicExpandedFormatRow(_ member: WorkoutTemplateBlock, kind: WorkoutBlockGroupKind, roundPause: Bool,
                                        stations: [WorkoutTemplateBlock], stationIndex: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 4) {
            Button {
                if !member.isRestOrActiveRecovery && member.kind == .exercise &&
                    (member.exerciseID != nil || member.exerciseSlug != nil) {
                    overviewExerciseTargetIDs = [member.editorDragID]
                    selectedExerciseInfo = member
                } else {
                    openStudioStepEditor(blockID: member.editorDragID)
                }
            } label: {
                HStack(spacing: 10) {
                    if member.kind == .rest {
                        Image(systemName: "pause.circle")
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(width: 40)
                    } else {
                        blockArtwork(member, size: 40).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(roundPause ? tr("Rest between rounds", "Pause mellom rundene") :
                            localizedBlockTitle(member))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if member.isActiveRecovery {
                            Text(ATHLTHIntervalCardioExercise(block: member).title)
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(basicFormatMemberTarget(member))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            basicFormatExerciseMenu(member, kind: kind, stations: stations, index: stationIndex)
        }
        overviewLastWeight(member, leading: 50)
        }
    }

    /// Several steps shown on one row have one choice: remove them.
    private func overviewStepsMenu(_ item: ATHLTHBasicFormatProjection.Item, name: String) -> some View {
        Menu {
            Button(role: .destructive) {
                removeBasicContent(startingAt: item.id, representedSteps: item.representedSteps)
            } label: {
                Label(tr("Remove", "Fjern"), systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(minWidth: 40, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Options", "Valg") + ": " + name)
    }

    private func basicFormatMemberTarget(_ member: WorkoutTemplateBlock) -> String {
        if let seconds = member.durationSeconds { return ATHLTHWorkoutDurationEstimator.conciseDuration(seconds) }
        guard let repetitions = member.repetitions else { return member.targetText ?? "" }
        let weight = member.targetWeightKilograms.flatMap { value in
            value > 0 ? value.formatted(.number.precision(.fractionLength(0...2))) + " kg" : nil
        }
        return ["\(repetitions) reps", weight].compactMap { $0 }.joined(separator: " · ")
    }

    /// Weights in a shared workout belong to everyone, so none is suggested there.
    @ViewBuilder
    private func overviewLastWeight(_ block: WorkoutTemplateBlock, leading: CGFloat) -> some View {
        if session.signedIn, !editorDestination.isShared, ATHLTHLastLift.applies(to: block),
           let snapshot = block.exerciseSnapshot ?? exerciseLibrary.entryForWorkoutArtwork(block)?.exercise.snapshot {
            ATHLTHOverviewLastWeightLine(
                snapshot: snapshot, ownerID: session.profile.userID,
                chosenWeight: block.targetWeightKilograms, leading: leading
            ) { weight in
                guard let index = blocks.firstIndex(where: { $0.editorDragID == block.editorDragID }),
                      blocks[index].targetWeightKilograms == nil else { return }
                blocks[index].targetWeightKilograms = weight
                persistWorkoutDraft()
            }
        }
    }

    private var saveIssue: ATHLTHWorkoutSaveIssue? {
        // An empty day in a plan is a rest day, not something to finish.
        guard !canSave, !(blocks.isEmpty && planDayNavigation != nil) else { return nil }
        return ATHLTHWorkoutSaveIssue.first(
            in: blocks,
            hasTraining: hasRunning || hasStrength || hasCycling || hasTimedWellness,
            lengthMissing: editorDestination.requiresCalendarEstimate && resolvedDurationMinutes == nil)
    }

    /// Why the main button is grey. A tap goes to what is missing.
    @ViewBuilder
    private var saveIssueHint: some View {
        if let issue = saveIssue {
            Button { resolveSaveIssue(issue) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.circle")
                        .accessibilityHidden(true)
                    Text(issue.message)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(studioInk)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Goes to what is missing", "Går til det som mangler"))
            .accessibilityIdentifier("athlth-workout-save-issue")
        }
    }

    private func resolveSaveIssue(_ issue: ATHLTHWorkoutSaveIssue) {
        switch issue {
        case .needsExercise:
            selectedPhase = .main
            openExercisePicker()
        case let .tooFewExercises(group, kind, _):
            expandedBasicFormats.insert(group)
            if kind != .dropSet, mayInsertStrengthModes,
               let phase = blocks.first(where: { $0.groupID == group })?.resolvedPhase {
                studioActionAddExerciseToSuperset(phase, group)
                persistWorkoutDraft()
            } else {
                basicFormatSelection = BasicFormatSelection(id: group)
            }
        case .dropSetWeightMissing(let block), .dropSetWeightNotLower(let block), .needsLength(let block, _):
            openStudioStepEditor(blockID: block)
        }
    }

    /// Outdoor workouts on a route, when it is known what time they start.
    private var overviewWeather: AnyView {
        guard hasOutdoorCardio, let route = activeRoute else { return AnyView(EmptyView()) }
        let now = Date()
        let startsNow = quickStartFooter != nil
        let hour: Date?
        if startsNow {
            hour = ATHLTHPlannedWorkoutWeather.wholeHour(now)
        } else if let plannedDate, plannedDate.timeIntervalSinceReferenceDate > 0 {
            hour = ATHLTHPlannedWorkoutWeather.hour(for: studioBasicDate, now: now)
        } else {
            hour = nil
        }
        guard let hour else { return AnyView(EmptyView()) }
        return AnyView(ATHLTHPlannedWorkoutWeatherRow(route: route, hour: hour, startsNow: startsNow))
    }

    private func basicFormatExerciseMenu(_ member: WorkoutTemplateBlock, kind: WorkoutBlockGroupKind,
                                         stations: [WorkoutTemplateBlock], index: Int?) -> some View {
        let canMove = ATHLTHStudioBlockReorder.canExtractStation(member)
        return Menu {
            Button {
                openStudioStepEditor(blockID: member.editorDragID)
            } label: {
                Label(tr("Edit targets", "Rediger mål"), systemImage: "slider.horizontal.3")
            }
            if supportsCompatibleReplacement(member) {
                Button {
                    selectedExerciseReplacement = member
                } label: {
                    Label(tr("Find alternatives", "Finn alternativer"), systemImage: "arrow.left.arrow.right")
                }
            }
            if canMove, let index {
                if index > 0 {
                    Button {
                        studioActionMoveSupersetMember(member.editorDragID, stations[index - 1].editorDragID)
                        scheduleWorkoutDraftCheckpoint()
                    } label: { Label(tr("Move up", "Flytt opp"), systemImage: "arrow.up") }
                }
                if index + 1 < stations.count {
                    Button {
                        studioActionMoveSupersetMember(member.editorDragID, stations[index + 1].editorDragID)
                        scheduleWorkoutDraftCheckpoint()
                    } label: { Label(tr("Move down", "Flytt ned"), systemImage: "arrow.down") }
                }
                Menu {
                    ForEach(WorkoutPhaseKind.allCases.filter { $0 != .recovery && $0 != member.resolvedPhase }) { phase in
                        Button {
                            let updated = ATHLTHStudioBlockReorder.extractingStation(member.editorDragID, to: phase, over: nil, in: blocks)
                            guard updated != blocks else { return }
                            studioVisiblePhases.insert(phase)
                            blocks = updated
                            expandedBlockIndex = nil
                            persistWorkoutDraft()
                        } label: { Label(phase.title, systemImage: phase.symbol) }
                    }
                } label: {
                    Label(tr("Move to section", "Flytt til øktdel"), systemImage: "arrow.up.arrow.down")
                }
            }
            if let group = member.groupID, !member.isRestOrActiveRecovery,
               kind.isStrengthGroup && (kind != .dropSet || stations.count > kind.minimumStrengthExercises) {
                Divider()
                Button(role: .destructive) {
                    removeFormatPickerStation(member.editorDragID, groupID: group, kind: kind)
                } label: {
                    Label(tr("Remove exercise", "Fjern øvelse"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Exercise options", "Øvelsesvalg") + ": " + localizedBlockTitle(member))
    }

    @ViewBuilder
    private func basicFormatDetail(_ group: UUID, scopedRecovery: Bool? = nil) -> some View {
        let members = blocks.filter { $0.groupID == group }
        let kind = members.first?.groupKind ?? .intervals
        let summary = ATHLTHBasicFormatProjection.Summary(kind: kind, members: members)
        if kind == .intervals, ATHLTHIntervalRecipeEditing.summary(for: group, in: blocks) != nil {
            ATHLTHIntervalGroupAdjustmentView(
                groupID: group, blocks: blocks,
                initiallyShowRecovery: scopedRecovery == true,
                scopedRecovery: scopedRecovery,
                settingsOnly: false,
                showsIndividualSteps: false
            ) { replacement in
                studioActionAdjustInterval(group, replacement)
            }
        } else {
            NavigationStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ATHLTHWorkoutContentCard(
                            title: summary.title,
                            category: tr("Workout format", "Treningsformat"),
                            summary: summary.detail,
                            metrics: ATHLTHWorkoutContentMetric.format(kind, members: members), formatMembers: members
                        ) {
                            ATHLTHWorkoutFormatArtwork(kind: kind, size: 88)
                        }
                        ATHLTHStepExtrasSummary(blocks: blocks, target: .group(group))
                        if kind.isStrengthGroup {
                            DisclosureGroup(tr("How to perform", "Slik gjennomføres formatet")) {
                                Text(ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(kind: kind, members: members))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .tint(studioAccent)
                            .padding(12)
                            .athlthPlanCard(radius: 14)
                            if kind != .amrap && kind != .dropSet {
                                Stepper(tr("Rounds", "Runder") + ": \(members.first?.groupRounds ?? 1)",
                                        value: Binding(get: { members.first?.groupRounds ?? 1 },
                                                       set: { studioActionSetSupersetRounds(group, $0); persistWorkoutDraft() }),
                                        in: 1...20)
                            }
                            if kind.usesGroupClock {
                                Picker(tr("Time", "Tid"), selection: Binding(
                                    get: { Int(members.first?.groupClockSeconds ?? (kind == .amrap ? 720 : 60)) },
                                    set: { studioActionSetGroupClock(group, Double($0)); persistWorkoutDraft() }
                                )) {
                                    ForEach(Array(Set((kind == .amrap ? [300, 480, 600, 720, 900, 1200, 1800] : [60, 90, 120, 180]) + [Int(members.first?.groupClockSeconds ?? (kind == .amrap ? 720 : 60))])).sorted(), id: \.self) { seconds in
                                        Text(ATHLTHWorkoutDurationEstimator.conciseDuration(Double(seconds))).tag(seconds)
                                    }
                                }
                            }
                        }
                        Text(tr("Workout contents", "Dette inneholder økten"))
                            .font(.headline)
                            .foregroundStyle(studioInk)
                        ForEach(Array(members.enumerated()), id: \.element.editorDragID) { index, member in
                            Button {
                                basicFormatStepAfterDismiss = member.editorDragID
                                basicFormatSelection = nil
                            } label: {
                                HStack(spacing: 12) {
                                    blockArtwork(member, size: 52).accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(member.isRestOrActiveRecovery && kind.canInsertRoundPause && index == members.count - 1
                                             ? tr("Rest between rounds", "Pause mellom rundene") : ATHLTHWorkoutSelectionOverview.baseExerciseTitle(member))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(studioInk)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if let targets = member.targetText, !targets.isEmpty {
                                            Text(targets)
                                                .font(.caption)
                                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right").font(.caption)
                                        .foregroundStyle(studioAccent)
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                    }
                    .padding(16)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                .navigationTitle(kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .modifier(ATHLTHStepExtrasAccess(blocks: $blocks, target: .group(group), offersMeasurements: false))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Done", "Ferdig")) { basicFormatSelection = nil }
                    }
                }
            }
        }
    }

    // Reuse the canonical phase-aware reorder policy. Only entire groups
    // and ordinary ungrouped exercises are movable in the overview.
    private func canReorderOverviewStep(_ block: WorkoutTemplateBlock) -> Bool {
        block.groupID == nil && block.compoundExerciseID == nil &&
            block.assessmentMethod == nil && !block.isRestOrActiveRecovery &&
            (block.kind == .run || block.kind == .exercise)
    }

    /// The neighbor a part changes place with, within its own section.
    private func overviewMoveTarget(
        from position: Int, by step: Int, in items: [ATHLTHBasicFormatProjection.Item]
    ) -> (id: UUID, phase: WorkoutPhaseKind)? {
        guard items.indices.contains(position), items.indices.contains(position + step),
              blocks.indices.contains(items[position].id), blocks.indices.contains(items[position + step].id) else { return nil }
        let part = blocks[items[position].id], neighbor = blocks[items[position + step].id]
        guard neighbor.resolvedPhase == part.resolvedPhase,
              neighbor.groupID != nil || !neighbor.isRestOrActiveRecovery else { return nil }
        return (neighbor.editorDragID, neighbor.resolvedPhase)
    }

    /// An exercise and its own pause are one part and always move together.
    private func overviewMoveMenu(
        _ part: WorkoutTemplateBlock, withPause: Bool, position: Int,
        items: [ATHLTHBasicFormatProjection.Item]
    ) -> some View {
        let id = part.editorDragID
        let up = overviewMoveTarget(from: position, by: -1, in: items)
        let down = overviewMoveTarget(from: position, by: 1, in: items)
        let title = withPause ? tr("Move part with pause", "Flytt del med pause") : tr("Move part", "Flytt del")
        return Menu {
            if let up {
                Button { moveOverviewPart(id, to: up.phase, over: up.id) } label: {
                    Label(tr("Up", "Opp"), systemImage: "arrow.up")
                }
            }
            if let down {
                Button { moveOverviewPart(id, to: down.phase, over: down.id) } label: {
                    Label(tr("Down", "Ned"), systemImage: "arrow.down")
                }
            }
            ForEach(WorkoutPhaseKind.allCases.filter { $0 != .recovery }) { phase in
                Button { moveOverviewPart(id, to: phase, over: nil) } label: {
                    Label(phase.title, systemImage: part.resolvedPhase == phase ? "checkmark" : phase.symbol)
                }
                .disabled(part.resolvedPhase == phase)
            }
        } label: {
            Label(title, systemImage: "arrow.up.arrow.down")
        }
    }

    private func moveOverviewPart(_ id: UUID, to phase: WorkoutPhaseKind, over target: UUID?) {
        let moved = ATHLTHStudioBlockReorder.moving(id, to: phase, over: target, in: blocks, carryingPause: true)
        guard moved.map(\.editorDragID) != blocks.map(\.editorDragID) || moved != blocks else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            blocks = moved
            studioVisiblePhases.insert(phase)
            expandedBlockIndex = nil
            resequence()
        }
        persistWorkoutDraft()
    }

    private func overviewSectionReorderHandle(_ id: UUID) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("athlthOverviewCardDrag"))
            } action: { _, frame in
                overviewLiveDrag.gripFrames[id] = frame
            }
            .accessibilityHidden(true)
    }

    private func overviewEmptyPhases(between previous: WorkoutPhaseKind?, and next: WorkoutPhaseKind?) -> [WorkoutPhaseKind] {
        let ordered = WorkoutPhaseKind.allCases
        let occupied = Set(blocks.map(\.resolvedPhase))
        let lower = previous.flatMap { ordered.firstIndex(of: $0) } ?? -1
        let upper = next.flatMap { ordered.firstIndex(of: $0) } ?? ordered.count
        return ordered.enumerated().compactMap { index, phase in
            guard index > lower, index < upper,
                  studioVisiblePhases.contains(phase), !occupied.contains(phase) else { return nil }
            return phase
        }
    }

    private func overviewPhaseDropHeading(_ phase: WorkoutPhaseKind) -> some View {
        Text(phase.title)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
            .padding(.leading, 5)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("athlthOverviewCardDrag"))
            } action: { _, frame in
                overviewLiveDrag.phaseFrames[phase] = frame
            }
            .onDisappear { overviewLiveDrag.phaseFrames.removeValue(forKey: phase) }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("athlth-overview-drop-phase-" + phase.rawValue)
    }

    @ViewBuilder private func overviewDraggable<Content: View>(_ id: UUID?, @ViewBuilder content: () -> Content) -> some View {
        if let id {
            content()
                .modifier(ATHLTHLiveCardDragModifier(drag: overviewLiveDrag, id: id,
                    coordinateSpace: "athlthOverviewCardDrag"))
                .accessibilityHint(tr("Hold the handle to move the whole card", "Hold i håndtaket for å flytte hele kortet"))
        } else { content() }
    }

    private var overviewReorderRows: [ATHLTHLiveCardDrag.Row] {
        var seen = Set<UUID>()
        return blocks.compactMap { block in
            let id = block.groupID ?? block.editorDragID
            guard (block.groupID != nil || canReorderOverviewStep(block)),
                  seen.insert(id).inserted, overviewLiveDrag.frames[id] != nil else { return nil }
            return .init(id: id, phase: block.resolvedPhase)
        }
    }

    private func updateOverviewLiveReorder(start: CGPoint, point: CGPoint) {
        let rows = overviewReorderRows
        if overviewLiveDrag.activeID == nil {
            guard overviewLiveDrag.begin(at: start, rows: rows,
                blocks: blocks, phases: studioVisiblePhases, gripWidth: 64) else { return }
            setReorderActivity(true)
        }
        guard let id = overviewLiveDrag.activeID else { return }
        let direction = overviewLiveDrag.track(point)
        guard let destination = overviewLiveDrag.destination(rows: rows, direction: direction,
            point: point) else { return }
        let phase: WorkoutPhaseKind
        let target: UUID?
        switch destination {
        case .row(let row): phase = row.phase; target = row.id
        case .phase(let value): phase = value; target = nil
        }
        let moved = ATHLTHStudioBlockReorder.movingOverviewSection(id, to: phase, over: target, in: blocks)
        guard moved != blocks else { return }
        withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.88)) {
            if let source = rows.first(where: { $0.id == id }) { studioVisiblePhases.insert(source.phase) }
            studioVisiblePhases.insert(phase)
            blocks = moved
            expandedBlockIndex = nil
        }
    }

    private func finishOverviewLiveReorder() {
        guard overviewLiveDrag.activeID != nil else { return }
        withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.9)) {
            overviewLiveDrag.reset()
        }
        setReorderActivity(false)
        persistWorkoutDraft()
    }

    private func cancelOverviewLiveReorder() {
        guard overviewLiveDrag.activeID != nil else { return }
        let original = overviewLiveDrag.originalBlocks
        let phases = overviewLiveDrag.originalPhases
        withAnimation(.easeOut(duration: 0.16)) {
            overviewLiveDrag.reset()
            blocks = original
            studioVisiblePhases = phases
        }
        setReorderActivity(false)
        persistWorkoutDraft()
    }

    @ViewBuilder private func overviewEnvironmentIcon(_ block: WorkoutTemplateBlock, appliesTo stepIDs: [UUID]? = nil) -> some View {
        let treadmill = ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block)
        let indoor = treadmill || (block.isIndoor ?? (studioBasicRunEnvironment != .outdoor))
        if block.routeID != nil {
            Image(systemName: "tree").font(.caption2).foregroundStyle(.secondary)
                .frame(width: 32, height: 28, alignment: .center)
                .accessibilityLabel(tr("Outdoor", "Ute"))
        } else if treadmill {
            Image(systemName: "house").font(.caption2).foregroundStyle(.secondary)
                .frame(width: 32, height: 28, alignment: .center)
                .accessibilityLabel(tr("Indoor treadmill", "Tredemølle innendørs"))
        } else {
            Menu {
                ForEach([false, true], id: \.self) { value in
                    Button {
                        let targets = Set(stepIDs ?? [block.editorDragID])
                        var updated = blocks
                        for index in updated.indices where targets.contains(updated[index].editorDragID) {
                            manualEnvironmentStepIDs.insert(updated[index].editorDragID)
                            updated[index] = ATHLTHPlannedRunStepEditor.applyingIndoor(value, to: updated[index])
                        }
                        blocks = updated
                        persistWorkoutDraft()
                    } label: {
                        Label(value ? tr("Indoor", "Inne") : tr("Outdoor", "Ute"), systemImage: value == indoor ? "checkmark" : value ? "house" : "tree")
                    }
                }
            } label: {
                Image(systemName: indoor ? "house" : "tree")
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(width: 32, height: 32, alignment: .center)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(tr("Exercise environment", "Miljø for øvelse"))
        }
    }

    private func openQuickStep(_ id: UUID) {
        updateRouteStepIfNeeded(id)
        guard let step = blocks.first(where: { $0.editorDragID == id }), step.groupID == nil,
              !step.isRestOrActiveRecovery, step.assessmentMethod == nil,
              step.kind == .run || step.kind == .exercise else { return }
        // The regular step inspector already exposes these targets in the
        // three-column iPad workbench. Never stack a duplicate quick sheet
        // over that inspector; preserve the sheet for compact layouts.
        if canOpenInlineStepInspector {
            openStudioStepEditor(blockID: id)
            return
        }
        quickStepDraft = step
    }

    private func supportsCompatibleReplacement(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .exercise && (block.repetitions ?? 0) > 0 &&
        block.durationSeconds == nil && block.individualSetTargets?.isEmpty != false &&
        block.compoundExerciseID == nil && block.sourceLoadAlternativesKilograms?.isEmpty != false &&
        (block.groupKind == nil || block.groupKind == .circuit || block.groupKind == .superset)
    }

    private func replacementOptions(for block: WorkoutTemplateBlock) -> [ExerciseLibraryEntry] {
        guard supportsCompatibleReplacement(block),
              let source = ATHLTHExerciseReferenceResolver.resolve(block, in: exerciseLibrary.selectableExercises)
        else { return [] }
        return ATHLTHExerciseAlternativePolicy.options(
            for: source, in: exerciseLibrary.selectableExercises,
            excludedIDs: ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID))
    }

    private func replaceCompatibleExercise(_ original: WorkoutTemplateBlock, with entry: ExerciseLibraryEntry) -> Bool {
        guard let index = blocks.firstIndex(where: { $0.editorDragID == original.editorDragID }),
              blocks[index] == original,
              let current = replacementOptions(for: original).first(where: { $0.id == entry.id }),
              current == entry else { return false }
        blocks[index] = compatibleReplacement(original, current)
        if let issue = onValidateSave?(workoutSnapshot()) {
            blocks[index] = original
            actionNotice = issue
            return false
        }
        persistWorkoutDraft()
        return true
    }

    private func compatibleReplacement(_ block: WorkoutTemplateBlock, _ entry: ExerciseLibraryEntry) -> WorkoutTemplateBlock {
        var replacement = block
        replacement.title = entry.canonicalName
        replacement.exerciseID = entry.id
        replacement.exerciseSlug = entry.sourceIdentifier
        replacement.exerciseSnapshot = entry.exercise.snapshot
        replacement.targetWeightKilograms = nil
        replacement.targetResistanceLevel = nil
        replacement.loadNote = nil
        replacement.notes = nil
        replacement.targetMovementTempo = nil
        replacement.targetRepsInReserve = nil
        replacement.assessmentMethod = ATHLTHAssessmentMethod.normalized(entry.exercise.assessmentMethod, for: replacement)
        return replacement
    }

    private func removeBasicContent(
        startingAt index: Int,
        representedSteps: Int
    ) {
        let previousBlocks = blocks
        let removedFreeRun = initialActivity == .running &&
            studioBasicRunMode == .free &&
            ATHLTHBasicFreeRunPolicy.isFreeRunning(previousBlocks)
        let remaining = ATHLTHBasicWorkoutContentsPolicy.removing(
            from: previousBlocks,
            startingAt: index,
            representedSteps: representedSteps
        )
        guard remaining.count != previousBlocks.count else { return }
        blocks = remaining
        if removedFreeRun && blocks.isEmpty {
            // The athlete deliberately deleted Free running. Do not
            // recreate it silently through workoutSnapshot() on Save.
            studioBasicRunMode = .structured
        }
        resequence()
        studioBasicOwnedBlockIDs.formIntersection(
            Set(blocks.map(\.editorDragID))
        )
        studioVisiblePhases = Set(blocks.map(\.resolvedPhase))
        if let routeID = selectedRouteID,
           ATHLTHBasicWorkoutRoutePolicy.shouldClearSelectedRoute(
               routeID: routeID, before: previousBlocks, after: blocks
           ) {
            selectedRouteID = blocks.first(where: { $0.kind == .run && $0.isIndoor != true && $0.routeID != nil })?.routeID
        }
        if blocks.isEmpty {
            basicContentsExpanded = true
            studioBasicWorkoutTitle = nil
        }
        savedToMyWorkouts = false
        persistWorkoutDraft()
    }

    /// Both the overview and builder use the same import decision.
    /// Present confirmation after the library sheet has fully dismissed.
    private func selectSavedWorkout(_ workout: PlannedSession) {
        if blocks.isEmpty {
            applyBasicLibraryWorkout(workout)
        } else {
            pendingBasicLibraryWorkout = workout
        }
    }

    /// Every step of an added workout is a real library exercise, in the
    /// section the library workout gave it.
    private func libraryImportRecipe(_ workout: PlannedSession) -> [WorkoutTemplateBlock] {
        let entries = exerciseLibrary.selectableExercises
        let recipe = ATHLTHLibraryRecipeSections.restoring(
            ATHLTHUnifiedWorkout.editorBlocks(from: workout),
            from: ATHLTHLibraryRecipeSections.source(for: workout)
        ).map { step -> WorkoutTemplateBlock in
            guard step.kind == .exercise, step.exerciseID == nil,
                  !ATHLTHFreeStrengthRecipePolicy.isFreeStrength(step),
                  let match = ATHLTHExerciseReferenceResolver.resolve(step, in: entries) else { return step }
            var linked = step
            linked.exerciseID = match.id
            linked.exerciseSlug = match.sourceIdentifier ?? step.exerciseSlug
            if linked.exerciseSnapshot?.instructions.isEmpty != false {
                linked.exerciseSnapshot = match.exercise.snapshot
            }
            return linked
        }
        return ATHLTHIntervalCardioExercise.bindingMissingReferences(
            recipe, entries: entries, includeOrdinaryRuns: true
        )
    }

    private func applyBasicLibraryWorkout(_ workout: PlannedSession) {
        let recipe = libraryImportRecipe(workout)
        guard !recipe.isEmpty,
              (allowsMixedRunningContent || ATHLTHStrengthModeAvailability.canImport(
                  recipe, initialActivity: initialActivity,
                  containsStrength: hasStrength
              )),
              (studioAdvanced || initialActivity == nil ||
                  ATHLTHBasicWorkoutImportPolicy.accepts(
                      blocks: recipe, initialActivity: initialActivity
                  )) else {
            actionNotice = tr(
                "This workout is not compatible with the selected activity.",
                "Denne økten passer ikke med den valgte treningsformen."
            )
            return
        }
        blocks = ATHLTHWorkoutPhasePlacement.importingWorkout(
            recipe.map(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment), into: [])
        studioBasicOwnedBlockIDs.removeAll()
        studioVisiblePhases = Set(blocks.map(\.resolvedPhase))
        selectedPhase = blocks.first?.resolvedPhase ?? .main
        selectedRouteID = workout.routeID
        manualDurationMinutes = workout.durationMinutes
        durationInputText = workout.durationMinutes.map(String.init) ?? ""
        title = workout.title
        studioBasicRunMode = ATHLTHBasicFreeRunPolicy.initialMode(
            blocks: blocks, routeID: selectedRouteID
        )
        studioBasicWorkoutTitle = workout.title
        savedToMyWorkouts = false
        resequence()
        releaseTripWarmupIfStrengthCannotCarryIt()
        persistWorkoutDraft()
    }

    private func applyBasicQuickActivity(_ choice: String) {
        blocks.removeAll()
        studioBasicOwnedBlockIDs.removeAll()
        studioVisiblePhases = [.main]
        selectedPhase = .main
        selectedRouteID = nil
        manualDurationMinutes = nil
        durationInputText = ""
        switch choice {
        case "walking", "running":
            title = choice == "walking" ? tr("Walk", "Gå") : tr("Run", "Løping")
            addRunBlock(activity: choice == "walking" ? .walking : .running)
            if let index = blocks.indices.last {
                blocks[index].distanceMeters = nil
                blocks[index].durationSeconds =
                    choice == "walking" ? 1_800 : 1_200
            }
        case "strength":
            title = tr("Free strength training", "Fri styrketrening")
            addFreeStrengthBlock(in: .main)
        case "cycling":
            title = tr("Cycling", "Sykling")
            addCyclingBlock()
        case "yoga":
            title = "Yoga"
            addWellnessBlock(.yoga)
        case "meditation":
            title = tr("Meditation", "Meditasjon")
            addWellnessBlock(.meditation)
        default:
            return
        }
        resequence()
        persistWorkoutDraft()
    }

    // Replaces the old fixed warmup/main/cooldown selector AND the second
    // legacy timeline on planned workouts. Only one phase/step UI exists.
    private var plannedStudio: AnyView {
        makePlannedStudio()
    }

    // Keep construction out of the enclosing layout's stack frame. The
    // build-150 dSYM identifies this accessor as the first app frame at
    // __chkstk_darwin during sheet presentation.
    @inline(never)
    private func makePlannedStudio() -> AnyView {
        let actions = ATHLTHPlannedStudioActions(
            canDropLibraryExercise: acceptsLibraryExerciseDrops,
            canMoveNativeBlock: session.signedIn,
            canInspectInterval: studioPanelCount == 3,
            dispatch: { action in performPlannedStudioAction(action) }
        )
        return AnyView(ATHLTHPlannedWorkoutStudioView(
            blocks: $blocks,
            visiblePhases: $studioVisiblePhases,
            selectedPhase: $selectedPhase,
            advanced: studioAdvanced,
            activity: initialActivity,
            hasSelectedRoute: activeRouteID != nil,
            actions: actions,
            allowsStrengthForms: mayInsertStrengthModes,
            showsEmbeddedDragLibrary: studioPanelCount != 3,
            inlineSelectedID: inlineStudioIntervalID ?? inlineStudioStepID,
            compactWorkbenchHeader: studioPanelCount > 1,
            onReorderActivityChanged: setReorderActivity
        ))
    }

    // Do not inline these operations into view construction. Every case
    // invokes the same original recipe mutation or presentation action.
    @inline(never)
    private func performPlannedStudioAction(_ action: ATHLTHPlannedStudioAction) -> Bool {
        switch action {
        case let .chooseFormat(phase, kind):
            chooseWorkoutFormat(kind, phase: phase)
            return true
        case .addRun(let phase):
            studioActionAddRun(phase)
            return true
        case .addWalk(let phase):
            studioActionAddWalk(phase)
            return true
        case .addIntervals(let phase):
            studioActionAddIntervals(phase)
            return true
        case .addRunningPreset(let phase, let preset):
            studioActionAddRunningPreset(phase, preset)
            return true
        case .addExercise(let phase):
            studioActionAddExercise(phase)
            return true
        case .dropLibraryExercise(let id, let phase, let target):
            return studioActionDropLibraryExercise(id, phase, target)
        case .nativeMove(let id, let phase, let target):
            return studioActionNativeMove(id, phase, target)
        case .addFreeStrength(let phase):
            studioActionAddFreeStrength(phase)
            return true
        case .addSuperset(let phase):
            studioActionAddSuperset(phase)
            return true
        case .addCircuit(let phase):
            studioActionAddCircuit(phase)
            return true
        case .addStrengthMode(let phase, let kind):
            studioActionAddStrengthMode(phase, kind)
            return true
        case .setGroupClock(let id, let seconds):
            studioActionSetGroupClock(id, seconds)
            return true
        case .setStationTransition(let id, let seconds):
            studioActionSetStationTransition(id, seconds)
            return true
        case .addDropStage(let id):
            studioActionAddDropStage(id)
            return true
        case .addExerciseToSuperset(let phase, let id):
            studioActionAddExerciseToSuperset(phase, id)
            return true
        case .addRestToSuperset(let phase, let id):
            studioActionAddRestToSuperset(phase, id)
            return true
        case .moveSupersetMember(let id, let targetID):
            studioActionMoveSupersetMember(id, targetID)
            return true
        case .setSupersetRounds(let id, let rounds):
            studioActionSetSupersetRounds(id, rounds)
            return true
        case .ungroupSuperset(let id):
            studioActionUngroupSuperset(id)
            return true
        case .deleteSuperset(let id):
            studioActionDeleteSuperset(id)
            return true
        case .addRest(let phase):
            studioActionAddRest(phase)
            return true
        case .addActiveRest(let phase):
            studioActionAddActiveRest(phase)
            return true
        case .addWorkout(let phase):
            studioActionAddWorkout(phase)
            return true
        case .chooseLibraryWorkout:
            studioActionChooseLibraryWorkout()
            return true
        case .selectRoute(let phase):
            studioActionSelectRoute(phase)
            return true
        case .buildRoute(let phase):
            studioActionBuildRoute(phase)
            return true
        case .addOther(let phase):
            studioActionAddOther(phase)
            return true
        case .edit(let id):
            studioActionEdit(id)
            return true
        case .quickEdit(let id):
            openQuickStep(id)
            return true
        case .exerciseInfo(let id):
            selectedExerciseInfo = blocks.first { $0.editorDragID == id }
            return true
        case .replaceExercise(let id):
            selectedExerciseReplacement = blocks.first { $0.editorDragID == id && supportsCompatibleReplacement($0) }
            return true
        case .inspectInterval(let id, let recovery):
            studioActionInspectInterval(id, recovery)
            return true
        case .move(let id, let phase, let targetID):
            studioActionMove(id, phase, targetID)
            return true
        case .extractStation(let id, let phase, let targetID):
            let updated = ATHLTHStudioBlockReorder.extractingStation(id, to: phase, over: targetID, in: blocks)
            guard updated != blocks else { return false }
            studioVisiblePhases.insert(phase)
            blocks = updated
            expandedBlockIndex = nil
            persistWorkoutDraft()
            return true
        case .duplicate(let id):
            studioActionDuplicate(id)
            return true
        case .remove(let id):
            studioActionRemove(id)
            return true
        case .removePhase(let phase):
            studioActionRemovePhase(phase)
            return true
        case .updateIntervalGroup(let id, let rounds, let finalRecovery):
            studioActionUpdateIntervalGroup(id, rounds, finalRecovery)
            return true
        case .adjustInterval(let id, let replacement):
            studioActionAdjustInterval(id, replacement)
            return true
        case .copyIntervalTargets(let id):
            studioActionCopyIntervalTargets(id)
            return true
        case .ungroupIntervals(let id):
            studioActionUngroupIntervals(id)
            return true
        case .deleteInterval(let id):
            studioActionDeleteInterval(id)
            return true
        }
    }

    @inline(never)
    private func studioActionAddRun(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        switch initialActivity {
        case nil, .running, .walking, .strength:
            combinedCardioPicker = false
            cardioPickerWalking = false
            showingRunningExercisePicker = true
        case .cycling:
            addCyclingBlock()
        case .mobility:
            addWellnessBlock(.stretching)
        default:
            addRunBlock()
        }

    }

    @inline(never)
    private func studioActionAddWalk(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        combinedCardioPicker = false
        cardioPickerWalking = true
        showingRunningExercisePicker = true

    }

    @inline(never)
    private func studioActionAddIntervals(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        let existingGroups = Set(blocks.compactMap(\.groupID))
        createIntervals()
        // Only individualize the NEW interval group. A warm-up
        // insert must never unexpectedly rewrite a later group.
        if let id = blocks.first(where: {
            $0.groupKind == .intervals &&
            $0.groupID.map { !existingGroups.contains($0) } == true
        })?.groupID,
           let individual = ATHLTHIntervalGroupEditing.individualSteps(
            in: blocks, groupID: id, keepingEditableGroup: true
           ) {
            blocks = individual
        }

    }

    @inline(never)
    private func studioActionAddRunningPreset(_ phase: WorkoutPhaseKind, _ preset: ATHLTHRunningExercisePreset) {
        selectedPhase = phase
        appendRunningExerciseBlocks(ATHLTHIntervalRecipeEditing.forEditing(preset.blocks(in: phase)))

    }

    @inline(never)
    private func studioActionAddExercise(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        openExercisePicker()

    }

    @inline(never)
    private func studioActionDropLibraryExercise(_ id: UUID, _ phase: WorkoutPhaseKind, _ target: UUID?) -> Bool {
        insertStudioLibraryExercise(id, phase: phase, before: target)

    }

    @inline(never)
    private func studioActionNativeMove(_ id: UUID, _ phase: WorkoutPhaseKind, _ target: UUID?) -> Bool {
        moveStudioNativeBlock(id, to: phase, before: target)

    }

    @inline(never)
    private func studioActionAddFreeStrength(_ phase: WorkoutPhaseKind) {
        guard mayInsertStrengthModes else { return }
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        addFreeStrengthBlock(in: phase)

    }

    @inline(never)
    private func studioActionAddSuperset(_ phase: WorkoutPhaseKind) {
        guard mayInsertStrengthModes else { return }
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        createSuperset()

    }

    @inline(never)
    private func studioActionAddCircuit(_ phase: WorkoutPhaseKind) {
        guard mayInsertStrengthModes else { return }
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        createCircuit()

    }

    @inline(never)
    private func studioActionAddStrengthMode(_ phase: WorkoutPhaseKind, _ kind: WorkoutBlockGroupKind) {
        guard mayInsertStrengthModes,
              [.emom, .amrap, .dropSet].contains(kind) else { return }
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        createStrengthMode(kind)

    }

    @inline(never)
    private func studioActionSetGroupClock(_ id: UUID, _ seconds: TimeInterval) {
        guard mayInsertStrengthModes,
              blocks.contains(where: {
                  $0.groupID == id && $0.groupKind?.usesGroupClock == true
              }),
              seconds.isFinite && (30...3_600).contains(seconds) else { return }
        for index in blocks.indices where blocks[index].groupID == id {
            blocks[index].groupClockSeconds = seconds
        }

    }

    @inline(never)
    private func studioActionSetStationTransition(_ id: UUID, _ seconds: Int) {
        guard (0...60).contains(seconds) else { return }
        for index in blocks.indices where blocks[index].groupID == id &&
            blocks[index].groupKind == .superset {
            blocks[index].restBetweenSetsSeconds = Double(seconds)
        }

    }

    @inline(never)
    private func studioActionAddDropStage(_ id: UUID) {
        guard mayInsertStrengthModes,
              blocks.filter({ $0.groupID == id }).count < 12,
              let previous = blocks.last(where: {
                $0.groupID == id && $0.groupKind == .dropSet &&
                $0.kind == .exercise
              }) else { return }
        // Repeat the same actual exercise with another independent
        // set target, not a new catalog exercise.
        var stage = previous
        stage.editorDragID = UUID()
        stage.targetWeightKilograms =
            previous.targetWeightKilograms.flatMap { previousWeight in
                previousWeight > 1
                    ? max(0.5, floor(previousWeight * 0.8 * 2) / 2)
                    : nil
            }
        stage.repetitions = max((previous.repetitions ?? 8) - 2, 1)
        stage.setCount = nil
        stage.restBetweenSetsSeconds = nil
        insertBlock(stage, toGroup: id)

    }

    @inline(never)
    private func studioActionAddExerciseToSuperset(_ phase: WorkoutPhaseKind, _ id: UUID) {
        guard mayInsertStrengthModes,
              blocks.contains(where: {
                  $0.groupID == id && $0.groupKind?.isStrengthGroup == true
              }) else { return }
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        openExercisePicker(for: id)

    }

    @inline(never)
    private func studioActionAddRestToSuperset(_ phase: WorkoutPhaseKind, _ id: UUID) {
        guard mayInsertStrengthModes,
              blocks.contains(where: {
                  $0.groupID == id && $0.groupKind?.canInsertRoundPause == true
              }) else { return }
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        // One end-of-round rest; the execution engine omits the
        // final recovery on the last round.
        guard !blocks.contains(where: {
            $0.groupID == id && $0.isRestOrActiveRecovery
        }) else { return }
        addRestBlock(toGroup: id)

    }

    @inline(never)
    private func studioActionMoveSupersetMember(_ id: UUID, _ targetID: UUID) {
        moveDraggedGroupMember(id, over: targetID)

    }

    @inline(never)
    private func studioActionSetSupersetRounds(_ id: UUID, _ rounds: Int) {
        guard (1...20).contains(rounds) else { return }
        for index in blocks.indices where
            blocks[index].groupID == id &&
            blocks[index].groupKind?.isStrengthGroup == true {
            blocks[index].groupRounds = rounds
        }

    }

    @inline(never)
    private func studioActionUngroupSuperset(_ id: UUID) {
        for index in blocks.indices where
            blocks[index].groupID == id &&
            blocks[index].groupKind?.isStrengthGroup == true {
            blocks[index].groupID = nil
            blocks[index].groupKind = nil
            blocks[index].groupRounds = nil
            // An ungrouped exercise executes once rather than
            // inheriting rounds from a supersett or circuit.
            blocks[index].setCount = 1
        }

    }

    @inline(never)
    private func studioActionDeleteSuperset(_ id: UUID) {
        blocks.removeAll {
            $0.groupID == id && $0.groupKind?.isStrengthGroup == true
        }
        resequence()

    }

    @inline(never)
    private func studioActionAddRest(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        addRestBlock()

    }

    @inline(never)
    private func studioActionAddActiveRest(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        addActiveRecoveryBlock(preservingSelectedPhase: true)

    }

    @inline(never)
    private func studioActionAddWorkout(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        savedWorkoutActivityScope = .primary(for: initialActivity)
        showingSavedWorkoutPicker = true

    }

    @inline(never)
    private func studioActionChooseLibraryWorkout() {
        savedWorkoutActivityScope = .primary(for: initialActivity)
        // Reuse the existing ATHLTH / Mine workout selection, not a
        // file picker or a second workout engine.
        showingSavedWorkoutPicker = true

    }

    @inline(never)
    private func studioActionSelectRoute(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        studioRoutePhase = phase
        showingStudioRoutePicker = true

    }

    @inline(never)
    private func studioActionBuildRoute(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        studioRoutePhase = phase
        showingStudioRouteBuilder = true

    }

    @inline(never)
    private func studioActionAddOther(_ phase: WorkoutPhaseKind) {
        selectedPhase = phase
        addingOtherRunningContent = true
        blockPickerPage = .all
        showingBlockPicker = true

    }

    @inline(never)
    private func studioActionEdit(_ id: UUID) {
        openStudioStepEditor(blockID: id)

    }

    @inline(never)
    private func studioActionInspectInterval(_ id: UUID, _ recovery: Bool) {
        inlineStudioIntervalID = id
        inlineStudioStepID = blocks.first(where: {
            $0.groupID == id && $0.isRestOrActiveRecovery == recovery
        })?.editorDragID ?? blocks.first(where: { $0.groupID == id })?.editorDragID

    }

    @inline(never)
    private func studioActionMove(_ id: UUID, _ phase: WorkoutPhaseKind, _ targetID: UUID?) {
        moveStudioBlock(id, to: phase, before: targetID)

    }

    /// Puts a pause directly after one exercise, in the same section.
    private func studioActionAddPause(after id: UUID, active: Bool) {
        guard let index = blocks.firstIndex(where: { $0.editorDragID == id }) else { return }
        let rest = WorkoutTemplateBlock(
            sequence: 0, kind: .rest, title: tr("Rest", "Pause"),
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 60,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: blocks[index].resolvedPhase
        )
        var pause = rest
        if active {
            var recovery = ATHLTHActiveRecovery.convert(rest, active: true)
            recovery.phase = blocks[index].resolvedPhase
            pause = ATHLTHIntervalCardioExercise.bindingMissingReferences(
                [recovery], entries: exerciseLibrary.selectableExercises).first ?? recovery
        }
        blocks.insert(pause, at: index + 1)
        resequence()
        savedToMyWorkouts = false
        persistWorkoutDraft()
    }

    @inline(never)
    private func studioActionDuplicate(_ id: UUID) {
        guard let index = blocks.firstIndex(where: { $0.editorDragID == id }),
              (blocks[index].kind == .run || blocks[index].kind == .exercise),
              blocks[index].groupID == nil,
              !blocks[index].isRestOrActiveRecovery,
              blocks[index].compoundExerciseID == nil,
              blocks[index].assessmentMethod == nil else { return }
        var copy = blocks[index]
        copy.editorDragID = UUID()
        copy.measurementStepID = nil
        copy.ghostSegmentID = nil
        copy.intervalGhostConfiguration = nil
        copy.assessmentScope = nil
        blocks.insert(copy, at: index + 1)
        resequence()

    }

    @inline(never)
    private func studioActionRemove(_ id: UUID) {
        guard let index = blocks.firstIndex(where: {
            $0.editorDragID == id
        }) else { return }
        let removed = blocks[index]
        let groupID = removed.groupID
        let previousTitle = session.workoutRoute(selectedRouteID)?.title
        let previousSelection = ATHLTHPlannedRoutePreviewPolicy.selectedRouteIDAfterDeleting(
            removed, selectedRouteID: selectedRouteID, routeTitle: previousTitle
        )
        blocks.remove(at: index)
        selectedRouteID = previousSelection ?? blocks.first(where: {
            $0.kind == .run && $0.isIndoor != true && $0.routeID != nil
        })?.routeID
        if let groupID,
           blocks.filter({ $0.groupID == groupID }).count < 2 {
            for i in blocks.indices where blocks[i].groupID == groupID {
                blocks[i].groupID = nil
                blocks[i].groupKind = nil
                blocks[i].groupRounds = nil
            }
        }
        resequence()

    }

    @inline(never)
    private func studioActionRemovePhase(_ phase: WorkoutPhaseKind) {
        // Delete the entire visible category and its underlying
        // execution steps. A hidden recovery phase can be displayed
        // inside Hoveddel; those steps must be removed with it.
        let routeTitle = session.workoutRoute(selectedRouteID)?.title
        let remaining = ATHLTHWorkoutPhaseDeletionPolicy.removing(
            phase, from: blocks, visiblePhases: studioVisiblePhases
        )
        blocks = remaining
        selectedRouteID = ATHLTHPlannedRoutePreviewPolicy.activeRouteID(
            selectedRouteID: selectedRouteID,
            routeTitle: routeTitle,
            blocks: remaining
        )
        studioBasicOwnedBlockIDs.formIntersection(
            Set(remaining.map(\.editorDragID))
        )
        studioVisiblePhases.remove(phase)
        if selectedPhase == phase {
            selectedPhase = studioVisiblePhases.first ??
                remaining.first?.resolvedPhase ?? .main
        }
        // Deleting a category does not remove another category
        // or implicitly recreate the one just removed.

    }

    @inline(never)
    private func studioActionUpdateIntervalGroup(_ id: UUID, _ rounds: Int, _ finalRecovery: Bool) {
        if let updated = ATHLTHIntervalRecipeEditing.changing(
            blocks, groupID: id, rounds: rounds,
            finalRecovery: finalRecovery
        ) {
            blocks = updated
            persistWorkoutDraft()
        }

    }

    @inline(never)
    private func studioActionAdjustInterval(_ id: UUID, _ replacement: [WorkoutTemplateBlock]) {
        if let updated = ATHLTHIntervalRecipeEditing.replacingGroup(
            blocks, groupID: id, with: replacement
        ) {
            blocks = updated
            persistWorkoutDraft()
        }

    }

    @inline(never)
    private func studioActionCopyIntervalTargets(_ id: UUID) {
        if let updated = ATHLTHIntervalRecipeEditing.copyingFirstEffortTargets(
            in: blocks, groupID: id
        ) {
            blocks = ATHLTHIntervalCardioExercise.bindingMissingReferences(
                updated, entries: exerciseLibrary.selectableExercises)
            persistWorkoutDraft()
        }

    }

    @inline(never)
    private func studioActionUngroupIntervals(_ id: UUID) {
        blocks = ATHLTHIntervalRecipeEditing.ungrouping(
            blocks, groupID: id
        )
        persistWorkoutDraft()

    }

    @inline(never)
    private func studioActionDeleteInterval(_ id: UUID) {
        guard let remaining = ATHLTHIntervalRecipeEditing.removing(
            blocks, groupID: id
        ) else { return }
        let routeTitle = session.workoutRoute(selectedRouteID)?.title
        blocks = remaining
        selectedRouteID = ATHLTHPlannedRoutePreviewPolicy.activeRouteID(
            selectedRouteID: selectedRouteID,
            routeTitle: routeTitle, blocks: remaining
        )
        studioBasicOwnedBlockIDs.formIntersection(
            Set(remaining.map(\.editorDragID))
        )
        persistWorkoutDraft()

    }

    private func openStudioStepEditor(blockID: UUID) {
        // Do not present an empty sheet while a workout/draft is initializing.
        guard studioStepEditorSelection == nil,
              let selection = ATHLTHWorkoutStudioStepEditorSelection(
                blockID: blockID, blocks: blocks
              ) else { return }
        updateRouteStepIfNeeded(blockID)
        if canOpenInlineStepInspector {
            inlineStudioIntervalID = nil
            inlineStudioStepID = blockID
            if let index = blocks.firstIndex(where: { $0.editorDragID == blockID }) {
                let original = blocks[index]
                let normalized = ATHLTHZonedLocalization.normalizeLegacyImportedStep(
                    ATHLTHRunningLibraryExerciseAdapter.adapt(original)
                )
                if original != normalized { blocks[index] = normalized }
                updateRouteStepIfNeeded(blockID)
            }
        } else {
            studioStepEditorSelection = selection
        }
    }

    /// The same Basic entry hierarchy is used when planning a strength
    /// workout on a calendar day. Advanced retains the full timeline and
    /// every selected exercise/group is preserved while switching modes.
    private func replaceBasicRunningGoal() {
        guard !studioAdvanced, true,
              initialActivity == .running,
              studioBasicGoalSelected else { return }
        removeBasicOwnedBlocks()
        let recipe = ATHLTHBasicRunGoalRecipe.make(
            id: UUID(), title: title, kind: studioBasicGoalKind,
            distanceKilometers: studioBasicGoalDistance,
            timeMinutes: studioBasicGoalMinutes,
            paceSecondsPerKilometer: studioBasicGoalPace,
            heartRateZone: studioBasicGoalZone,
            environment: studioBasicRunEnvironment
        )
        let additions = recipe.resolvedWorkoutBlocks.map { step -> WorkoutTemplateBlock in
            var block = step
            block.phase = .main
            return block
        }
        studioBasicOwnedBlockIDs.formUnion(additions.map(\.editorDragID))
        blocks.append(contentsOf: additions)
        resequence()
        studioBasicWorkoutTitle = recipe.title
    }

    private func removeBasicOwnedBlocks() {
        guard !studioBasicOwnedBlockIDs.isEmpty else { return }
        blocks.removeAll { studioBasicOwnedBlockIDs.contains($0.editorDragID) }
        studioBasicOwnedBlockIDs.removeAll()
        resequence()
    }

    private func applyTrainingPlace(_ point: PlannedWorkoutMeetingPoint?) {
        let same = point != nil &&
            point?.latitude == overviewTrainingPlace?.latitude &&
            point?.longitude == overviewTrainingPlace?.longitude
        overviewTrainingPlace = point
        showsTrainingPlace = point != nil
        if point == nil { showsTrainingPlace = false }
        if !same {
            trainingPlaceNotice = nil
            choosingTripOrigin = false
            tripOriginLatitude = nil
            tripOriginLongitude = nil
            removeTripWarmup()
        }
        persistWorkoutDraft()
    }

    private func buildTripWarmup(
        to point: PlannedWorkoutMeetingPoint,
        chosenOrigin: CLLocationCoordinate2D?
    ) async {
        buildingTripWarmup = true
        defer { buildingTripWarmup = false }
        let current = chosenOrigin == nil ? await ATHLTHTripOriginRequest().locate() : nil
        let origin = ATHLTHTripWarmup.startCoordinate(chosen: chosenOrigin, current: current)
        tripOriginLatitude = origin?.latitude
        tripOriginLongitude = origin?.longitude
        guard overviewTrainingPlace?.latitude == point.latitude,
              overviewTrainingPlace?.longitude == point.longitude else { return }
        guard let origin else {
            trainingPlaceNotice = tr(
                "The place is saved. Choose where you start, or open Maps from where you are.",
                "Stedet er lagret. Velg hvor du starter, eller åpne Kart fra der du er."
            )
            return
        }
        let running = initialActivity == .running || hasActualRunning
        guard let route = await ATHLTHTripRouteBuilder.walkingRoute(
            from: origin,
            to: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
            placeName: point.name, ownerID: session.profile.userID, running: running
        ) else {
            let straight = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
                .distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
            trainingPlaceNotice = straight < ATHLTHTripWarmup.minimumMeters
                ? tr("You are already there.", "Du er allerede der.")
                : tr("Could not draw the walk. Open Maps for directions.",
                     "Kunne ikke tegne gåturen. Åpne Kart for veibeskrivelse.")
            if straight < ATHLTHTripWarmup.minimumMeters { removeTripWarmup() }
            return
        }
        guard overviewTrainingPlace?.latitude == point.latitude else { return }
        removeTripWarmup()
        session.holdWorkoutRoute(route)
        tripWarmupRouteID = route.id
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: .run, title: route.title, exerciseSlug: nil,
            distanceMeters: route.distanceKilometers * 1_000, repetitions: nil,
            durationSeconds: nil, targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .warmup
        )
        block.cardioActivity = running ? .running : .walking
        block.routeID = route.id
        block.activityTag = ATHLTHTripWarmup.blockTag
        block.isIndoor = false
        studioVisiblePhases.insert(.warmup)
        insertBlock(block, toGroup: nil)
        let minutes = max(1, Int(((route.expectedTravelTimeSeconds ?? route.distanceKilometers * (running ? ATHLTHTripWarmup.easyRunSecondsPerKilometer : ATHLTHTripWarmup.walkingSecondsPerKilometer)) / 60).rounded()))
        trainingPlaceNotice = tr(
            "Warm-up to the place, about \(minutes) min. It does not change the workout.",
            "Oppvarming til stedet, omtrent \(minutes) min. Den endrer ikke økten."
        )
        persistWorkoutDraft()
    }

    private func removeTripWarmup() {
        guard tripWarmupRouteID != nil else { return }
        stripTripWarmupBlocks()
        persistWorkoutDraft()
    }

    private func stripTripWarmupBlocks() {
        guard let id = tripWarmupRouteID else { return }
        blocks.removeAll { $0.routeID == id }
        if selectedRouteID == id { selectedRouteID = nil }
        tripWarmupRouteID = nil
        resequence()
    }

    /// A later exercise must not delete the journey. Warm-up does not choose the sport.
    private func releaseTripWarmupIfStrengthCannotCarryIt() {
        guard let id = tripWarmupRouteID else { return }
        guard blocks.contains(where: { $0.routeID == id }) else {
            tripWarmupRouteID = nil
            return
        }
    }

    private func useRoute(_ route: TrainingRoute, in phase: WorkoutPhaseKind) {
        guard route.distanceKilometers.isFinite, route.distanceKilometers > 0 else { return }
        selectedPhase = phase
        // A walking workout in a training plan may have no initialActivity:
        // its source category lives on the existing canonical walking block.
        let isWalkingRoute = ATHLTHWalkingRouteAssignmentPolicy.isWalking(
            initialActivity: initialActivity,
            blocks: blocks,
            phase: phase
        )
        // An explicit route is an independent outdoor step. Only reuse an
        // untouched single open running/walking placeholder; never replace
        // an existing route, treadmill, or authored activity.
        if !studioAdvanced, blocks.count == 1,
           blocks[0].routeID == nil, blocks[0].kind == .run,
           blocks[0].isIndoor != true, blocks[0].treadmillInclinePercent == nil,
           (blocks[0].distanceMeters ?? 0) <= 0, (blocks[0].durationSeconds ?? 0) <= 0,
           blocks[0].groupID == nil, blocks[0].resolvedPhase == phase,
           initialActivity == .running || isWalkingRoute {
            blocks[0].routeID = route.id
            blocks[0].title = route.title
            blocks[0].distanceMeters = route.distanceKilometers * 1_000
            blocks[0].isIndoor = false
            blocks[0].durationSeconds = nil
            blocks[0].cardioActivity = isWalkingRoute ? .walking : .running
            selectedRouteID = route.id
            studioVisiblePhases.insert(phase)
            resequence()
            if usesDirectTrainTogetherSetup { synchronizeRunningEnvironment() }
            persistWorkoutDraft()
            return
        }
        let directRoute = blocks.isEmpty && studioVisiblePhases.isEmpty && phase == .main
        if !directRoute { studioVisiblePhases.insert(phase) }
        // Keep the first route as legacy session-level navigation fallback.
        if activeRouteID == nil { selectedRouteID = route.id }
        var routeRun = WorkoutTemplateBlock(
            sequence: 0, kind: .run, title: route.title,
            exerciseSlug: nil,
            distanceMeters: route.distanceKilometers * 1_000,
            repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: phase
        )
        routeRun.cardioActivity = isWalkingRoute ? .walking : .running
        routeRun.routeID = route.id
        routeRun.isIndoor = false
        insertBlock(routeRun, toGroup: nil)
        if usesDirectTrainTogetherSetup { synchronizeRunningEnvironment() }
        persistWorkoutDraft()
    }

    private var acceptsLibraryExerciseDrops: Bool {
        ATHLTHDeviceRole.isIPad && session.signedIn &&
            (initialActivity == .strength || initialActivity == nil || allowsMixedRunningContent)
    }

    private func validStudioDropTarget(_ target: UUID?, phase: WorkoutPhaseKind) -> Bool {
        guard let target else { return true }
        guard let index = blocks.firstIndex(where: { $0.editorDragID == target }) else { return false }
        return ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(
            at: index, in: blocks, visiblePhases: studioVisiblePhases
        ) == phase
    }

    private func insertStudioLibraryExercise(_ id: UUID, phase: WorkoutPhaseKind, before target: UUID?) -> Bool {
        guard acceptsLibraryExerciseDrops,
              validStudioDropTarget(target, phase: phase),
              let entry = exerciseLibrary.selectableExercises.first(where: { $0.id == id }) else { return false }
        let previousIDs = Set(blocks.map(\.editorDragID))
        selectedPhase = phase
        studioVisiblePhases.insert(phase)
        addExerciseBlock(entry)
        guard let inserted = blocks.first(where: { !previousIDs.contains($0.editorDragID) }) else { return false }
        if let target {
            blocks = ATHLTHStudioBlockReorder.moving(
                inserted.editorDragID, to: phase, over: target, in: blocks, insertBeforeTarget: true
            )
        }
        if studioPanelCount == 3 {
            inlineStudioIntervalID = nil
            inlineStudioStepID = inserted.editorDragID
        }
        persistWorkoutDraft()
        return true
    }

    private func moveStudioNativeBlock(_ id: UUID, to phase: WorkoutPhaseKind, before target: UUID?) -> Bool {
        guard session.signedIn,
              let source = blocks.first(where: { $0.editorDragID == id }),
              (ATHLTHDeviceRole.isIPad || source.groupID != nil),
              validStudioDropTarget(target, phase: phase) else { return false }
        let updated = ATHLTHStudioBlockReorder.moving(
            id, to: phase, over: target, in: blocks, insertBeforeTarget: true
        )
        guard updated != blocks else { return false }
        studioVisiblePhases.insert(phase)
        blocks = updated
        expandedBlockIndex = nil
        persistWorkoutDraft()
        return true
    }

    private func moveStudioBlock(
        _ id: UUID, to phase: WorkoutPhaseKind, before targetID: UUID?
    ) {
        guard blocks.contains(where: { $0.editorDragID == id }) else { return }
        let moved = ATHLTHStudioBlockReorder.moving(
            id, to: phase, over: targetID, in: blocks
        )
        guard moved.map(\.editorDragID) != blocks.map(\.editorDragID)
                || moved != blocks else { return }
        withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.86)) {
            studioVisiblePhases.insert(phase)
            blocks = moved
            expandedBlockIndex = nil
            resequence()
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 8) {
                Text(tr("WORKOUT", "TRENINGSØKT").uppercased() +
                     " (\(min(blocks.executionStepCount, 1_000)) " +
                     tr("STEPS", "STEG") + ")")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.25)
                    .foregroundStyle(studioInk.opacity(0.8))

                Spacer(minLength: 0)

                if !blocks.isEmpty {
                    Label(tr("Drag to reorder", "Dra for å endre rekkefølge"),
                          systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 10))
                        .foregroundStyle(studioInk.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.horizontal, 3)

            if blocks.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 27))
                        .foregroundStyle(studioAccent)
                    Text(tr("Your workout starts here",
                            "Treningsøkten din starter her"))
                        .font(.headline)
                    Text(tr("Choose an exercise, run, rest or group above.",
                            "Velg øvelse, løping, pause eller gruppe over."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        openExercisePicker()
                    } label: {
                        Label(tr("Add your first exercise", "Legg til første øvelse"),
                              systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(studioAccent)
                    .padding(.top, 7)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
                .athlthPlanCard(radius: 22, warm: true)
            } else {
                VStack(spacing: 11) {
                    ForEach(timelineSections) { section in
                        timelineDraggableSection(section)
                    }
                }
                .background(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(studioAccent.opacity(0.17))
                        .frame(width: 2)
                        .padding(.leading, 16)
                        .padding(.vertical, 22)
                }
            }
        }
    }

    // Keep the drag implementation separate from the timeline's ViewBuilder.
    // This avoids another deeply nested generic SwiftUI view type.
    private func timelineSectionContent(_ section: TimelineSection) -> some View {
        HStack(alignment: .top, spacing: 10) {
            timelineNumber(section.position + 1)
                .frame(width: 34)
            Group {
                if blocks[section.start].groupID != nil {
                    groupTimelineCard(startingAt: section.start)
                } else {
                    builderBlockRow(section.start, nested: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func timelineDraggableSection(_ section: TimelineSection) -> some View {
        let hovering = hoveredSectionID == section.id &&
            draggingSectionID != section.id
        return timelineSectionContent(section)
            .padding(.top, hovering ? 12 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 20))
            .overlay(alignment: .top) {
                if hovering {
                    Capsule()
                        .fill(studioAccent)
                        .frame(height: 3)
                        .padding(.horizontal, 10)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.16), value: hoveredSectionID)
            .onDrag {
                draggingSectionID = section.id
                hoveredSectionID = nil
                return NSItemProvider(object: section.id.uuidString as NSString)
            } preview: {
                timelineSectionContent(section)
                    .frame(width: 340)
                    .background(studioBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
            }
            .onDrop(
                of: [UTType.plainText],
                delegate: ATHLTHWorkoutTimelineDropDelegate(
                    targetID: section.id,
                    activeID: $draggingSectionID,
                    hoveredID: $hoveredSectionID,
                    reorder: moveDraggedSection
                )
            )
            .accessibilityHint(tr(
                "Long-press and drag the whole card to rearrange.",
                "Hold inne og dra hele kortet for å endre rekkefølgen."
            ))
    }

    private func timelineNumber(_ number: Int) -> some View {
        Text("\(number)")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(studioAccent)
            .frame(width: 33, height: 33)
            .background(Color(red: 0.87, green: 0.93, blue: 1.0), in: Circle())
            .overlay { Circle().strokeBorder(.white, lineWidth: 1.4) }
            .padding(.top, 8)
            .accessibilityLabel(tr("Section", "Del") + " \(number)")
    }

    private func groupTimelineCard(startingAt firstIndex: Int) -> some View {
        let first = blocks[firstIndex]
        let members = groupIndices(startingAt: firstIndex)
        let kind = first.groupKind ?? .intervals
        let id = first.groupID!
        let collapsed = collapsedGroupIDs.contains(id)
        let number = timelineStarts.filter {
            $0 <= firstIndex && blocks[$0].groupID != nil
        }.count
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let letter = String(letters[(max(number, 1) - 1) % letters.count])

        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 13))
                    .foregroundStyle(studioInk.opacity(0.36))
                    .frame(width: 20, height: 38)
                    .contentShape(Rectangle())
                    .accessibilityLabel(tr("Drag to reorder group",
                                           "Dra for å flytte gruppe"))

                Image(systemName: kind.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(studioAccent)
                    .frame(width: 40, height: 40)
                    .background(studioAccent.opacity(0.085),
                                in: RoundedRectangle(cornerRadius: 12))

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if collapsed {
                            collapsedGroupIDs.remove(id)
                        } else {
                            collapsedGroupIDs.insert(id)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(tr("Group", "Gruppe") + " " + letter + " – " + kind.title)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(2)
                            .foregroundStyle(studioInk)
                        Spacer(minLength: 0)
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(studioInk.opacity(0.58))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(1...20, id: \.self) { rounds in
                        Button("\(rounds) " + tr("rounds", "runder")) {
                            for index in blocks.indices where blocks[index].groupID == id {
                                blocks[index].groupRounds = rounds
                            }
                        }
                    }
                } label: {
                    Text("\(first.groupRounds ?? 3) " + tr("rounds", "runder"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(studioInk.opacity(0.82))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(height: 25)
                        .background(studioAccent.opacity(0.075), in: Capsule())
                }

                Menu {
                    if let pos = timelineStarts.firstIndex(of: firstIndex), pos > 0 {
                        Button(tr("Move group up", "Flytt gruppe opp"),
                               systemImage: "arrow.up") {
                            moveTimelineSection(startingAt: firstIndex, direction: -1)
                        }
                    }
                    if let pos = timelineStarts.firstIndex(of: firstIndex),
                       pos < timelineStarts.count - 1 {
                        Button(tr("Move group down", "Flytt gruppe ned"),
                               systemImage: "arrow.down") {
                            moveTimelineSection(startingAt: firstIndex, direction: 1)
                        }
                    }
                    Button(tr("Ungroup", "Løs opp gruppe"),
                           systemImage: "square.stack.3d.up") {
                        for index in members {
                            blocks[index].groupID = nil
                            blocks[index].groupKind = nil
                            blocks[index].groupRounds = nil
                        }
                        collapsedGroupIDs.remove(id)
                    }
                    Button(role: .destructive) {
                        blocks.removeAll { $0.groupID == id }
                        resequence()
                        collapsedGroupIDs.remove(id)
                        expandedBlockIndex = nil
                    } label: {
                        Label(tr("Delete group", "Slett gruppe"),
                              systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(studioInk.opacity(0.64))
                        .frame(width: 24, height: 36)
                }
            }

            if kind == .intervals {
                Text(intervalGroupSummary(members: members, rounds: first.groupRounds ?? 1))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(studioInk.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 51)
            }

            if !collapsed {
                VStack(spacing: 0) {
                    ForEach(members.map {
                        TimelineGroupMember(id: blocks[$0].editorDragID, index: $0)
                    }) { member in
                        let index = member.index
                        builderBlockRow(index, nested: true)
                            .padding(.top,
                                hoveredGroupMemberID == member.id &&
                                draggingGroupMemberID != member.id ? 9 : 0)
                            .overlay(alignment: .top) {
                                if hoveredGroupMemberID == member.id &&
                                    draggingGroupMemberID != member.id {
                                    Capsule()
                                        .fill(studioAccent)
                                        .frame(height: 2)
                                        .allowsHitTesting(false)
                                }
                            }
                            .animation(.easeInOut(duration: 0.16),
                                       value: hoveredGroupMemberID)
                            .contentShape(Rectangle())
                            .onDrag {
                                draggingGroupMemberID = blocks[index].editorDragID
                                hoveredGroupMemberID = nil
                                return NSItemProvider(
                                    object: blocks[index].editorDragID.uuidString as NSString
                                )
                            }
                            .onDrop(
                                of: [UTType.plainText],
                                delegate: ATHLTHWorkoutTimelineDropDelegate(
                                    targetID: blocks[index].editorDragID,
                                    activeID: $draggingGroupMemberID,
                                    hoveredID: $hoveredGroupMemberID,
                                    reorder: moveDraggedGroupMember
                                )
                            )
                        if index != members.last {
                            Divider()
                                .padding(.leading, 57)
                        }
                    }
                }

                if kind == .intervals {
                    Button {
                        if let individual = ATHLTHIntervalGroupEditing.individualSteps(
                            in: blocks, groupID: id
                        ) {
                            blocks = individual
                            collapsedGroupIDs.remove(id)
                            allRoundsExpandedIDs.remove(id)
                            expandedBlockIndex = firstIndex
                        }
                    } label: {
                        Label(tr("Customize each effort and recovery", "Tilpass hvert drag og hver pause"),
                              systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .disabled(!ATHLTHIntervalGroupEditing.canIndividualize(in: blocks, groupID: id))
                    Text(tr("Keeps the complete sequence and makes each effort editable on its own. Save the workout to keep your changes.",
                            "Hele rekkefølgen beholdes, og hvert drag kan redigeres separat. Lagre økten for å beholde endringene."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if allRoundsExpandedIDs.contains(id) {
                                allRoundsExpandedIDs.remove(id)
                            } else {
                                allRoundsExpandedIDs.insert(id)
                            }
                        }
                    } label: {
                        Label(
                            allRoundsExpandedIDs.contains(id)
                                ? tr("Hide all rounds", "Skjul alle intervaller")
                                : tr("Show all rounds", "Vis alle intervaller"),
                            systemImage: allRoundsExpandedIDs.contains(id)
                                ? "chevron.up" : "list.number"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(studioAccent)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 5)

                    if allRoundsExpandedIDs.contains(id) {
                        intervalFullTimeline(
                            memberIndices: members,
                            rounds: first.groupRounds ?? 1
                        )
                    }
                }

                if kind.isStrengthGroup &&
                    members.filter({ blocks[$0].kind == .exercise }).count <
                        kind.minimumStrengthExercises {
                    Label(kind == .circuit
                        ? tr("Add at least three exercises before saving.",
                             "Legg til minst tre øvelser før lagring.")
                        : tr("Add at least two exercises before saving.",
                             "Legg til minst to øvelser før lagring."),
                          systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Menu {
                    Button(tr("Exercise", "Øvelse"), systemImage: "dumbbell.fill") {
                        openExercisePicker(for: id)
                    }
                    if kind == .intervals {
                        Button(tr("Running", "Løping"), systemImage: "figure.run") {
                            addRunBlock(toGroup: id, activity: .running)
                        }
                        Button(tr("Walking", "Gåing"), systemImage: "figure.walk") {
                            addRunBlock(toGroup: id, activity: .walking)
                        }
                    }
                    if kind == .intervals || kind.canInsertRoundPause {
                        Button(tr("Rest", "Pause"), systemImage: "pause.fill") {
                            addRestBlock(toGroup: id)
                        }
                    }
                    if kind == .intervals {
                        Button(tr("Active recovery · jog", "Aktiv pause · jogg"),
                               systemImage: "figure.run") {
                            addActiveRecoveryBlock(toGroup: id)
                        }
                    }
                } label: {
                    Label(tr("Add to group", "Legg til i gruppen"),
                          systemImage: "plus.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(studioAccent)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: ATHLTHPlanDesign.minTapHeight)
                        .background(ATHLTHPlanDesign.selectedSurface,
                                    in: RoundedRectangle(cornerRadius: 11))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11)
                                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
                        }
                }
            }
        }
        .padding(13)
        .athlthPlanCard(radius: 21, warm: true)
    }

    private func intervalGroupSummary(members: [Int], rounds: Int) -> String {
        let description = members.map { intervalStepLabel(blocks[$0]) }
            .joined(separator: "  +  ")
        return String(max(rounds, 1)) + " " + tr("rounds", "runder") + " · " + description
    }

    private func intervalStepLabel(_ block: WorkoutTemplateBlock) -> String {
        let activity = block.isActiveRecovery
            ? tr("Active recovery jog", "Aktiv joggepause")
            : block.kind == .rest
            ? tr("Rest", "Pause")
            : block.kind == .run
            ? (block.cardioActivity ?? .running).title
            : localizedBlockTitle(block)
        let duration: String
        if let seconds = block.durationSeconds {
            duration = shortDuration(seconds)
        } else {
            duration = block.targetText ?? ""
        }
        return duration.isEmpty ? activity : duration + " " + activity.lowercased()
    }

    private func shortDuration(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded()))
        let mins = whole / 60
        let secs = whole % 60
        if mins > 0 && secs > 0 {
            return "\(mins) " + tr("min", "min") + " \(secs) " + tr("sec", "sek")
        }
        return mins > 0
            ? "\(mins) " + tr("min", "min")
            : "\(secs) " + tr("sec", "sek")
    }

    private func intervalFullTimeline(
        memberIndices: [Int], rounds: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(1...min(max(rounds, 1), ATHLTHIntervalRecipeEditing.maximumRounds), id: \.self) { round in
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Round", "Runde") + " \(round)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(studioInk)
                    ForEach(memberIndices, id: \.self) { index in
                        if !(round == min(max(rounds, 1), ATHLTHIntervalRecipeEditing.maximumRounds) &&
                             index == memberIndices.last &&
                             blocks[index].isRestOrActiveRecovery &&
                             rounds > 1) {
                            HStack(spacing: 8) {
                                Image(systemName: blocks[index].kind == .rest
                                      ? "pause.fill"
                                      : blocks[index].cardioActivity == .walking
                                      ? "figure.walk" : "figure.run")
                                    .frame(width: 20)
                                Text(intervalStepLabel(blocks[index]))
                            }
                            .font(.caption)
                            .foregroundStyle(studioInk.opacity(0.78))
                        }
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
                }
            }
        }
        .padding(.top, 4)
    }

    private func builderBlockRow(_ index: Int, nested: Bool = false) -> some View {
        let block = blocks[index]
        let isExpanded = expandedBlockIndex == index

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: nested ? 7 : 9) {
                if !nested {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 13))
                        .foregroundStyle(studioInk.opacity(0.34))
                        .frame(width: 18, height: 46)
                        .contentShape(Rectangle())
                        .accessibilityLabel(tr("Drag to reorder", "Dra for å flytte blokk"))
                }

                blockArtwork(block, size: nested ? 49 : 52)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        expandedBlockIndex = isExpanded ? nil : index
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(localizedBlockTitle(block))
                            .font(.system(size: nested ? 13 : 14, weight: .semibold))
                            .foregroundStyle(studioInk)
                            .lineLimit(2)

                        Text(block.resolvedPhase.title.uppercased())
                            .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
                            .tracking(0.7)
                            .foregroundStyle(studioAccent)
                        if let summary = block.targetText {
                            Text(summary)
                                .font(.system(size: 11))
                                .foregroundStyle(studioInk.opacity(0.62))
                                .lineLimit(2)
                        } else if block.kind == .exercise {
                            Text(tr("Adjust reps and load", "Juster reps og belastning"))
                                .font(.system(size: 11))
                                .foregroundStyle(studioInk.opacity(0.55))
                        } else {
                            Text(block.resolvedPhase.title)
                                .font(.system(size: 11))
                                .foregroundStyle(studioInk.opacity(0.55))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if block.kind == .exercise {
                    Button {
                        selectedExerciseInfo = block
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(studioAccent)
                            .frame(width: 34, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr(
                        "Exercise details", "Øvelsesinformasjon"
                    ))
                }

                Menu {
                    ForEach(WorkoutPhaseKind.allCases) { phase in
                        Button {
                            moveBlockToPhase(at: index, phase: phase)
                        } label: {
                            Label(phase.title, systemImage: phase.symbol)
                        }
                    }

                    if index > 0 &&
                       (block.groupID == nil || blocks[index - 1].groupID == block.groupID) {
                        Button(tr("Move up", "Flytt opp"), systemImage: "arrow.up") {
                            if block.groupID == nil {
                                moveTimelineSection(startingAt: index, direction: -1)
                            } else {
                                blocks.swapAt(index, index - 1)
                                resequence()
                                expandedBlockIndex = index - 1
                            }
                        }
                    }

                    if index < blocks.count - 1 &&
                       (block.groupID == nil || blocks[index + 1].groupID == block.groupID) {
                        Button(tr("Move down", "Flytt ned"), systemImage: "arrow.down") {
                            if block.groupID == nil {
                                moveTimelineSection(startingAt: index, direction: 1)
                            } else {
                                blocks.swapAt(index, index + 1)
                                resequence()
                                expandedBlockIndex = index + 1
                            }
                        }
                    }

                    Button(role: .destructive) {
                        let removedGroup = blocks[index].groupID
                        blocks.remove(at: index)
                        if let removedGroup,
                           blocks.filter({ $0.groupID == removedGroup }).count < 2 {
                            for i in blocks.indices where blocks[i].groupID == removedGroup {
                                blocks[i].groupID = nil
                                blocks[i].groupKind = nil
                                blocks[i].groupRounds = nil
                            }
                        }
                        resequence()
                        expandedBlockIndex = nil
                    } label: {
                        Label(tr("Remove", "Fjern"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(studioInk.opacity(0.65))
                        .frame(width: 24, height: 38)
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        expandedBlockIndex = isExpanded ? nil : index
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(studioInk.opacity(0.58))
                        .frame(width: 18, height: 38)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                Divider()
                Picker(tr("Section", "Del"), selection: Binding(
                    get: { blocks[index].resolvedPhase },
                    set: { moveBlockToPhase(at: index, phase: $0) }
                )) {
                    ForEach(WorkoutPhaseKind.allCases) { phase in
                        Label(phase.title, systemImage: phase.symbol).tag(phase)
                    }
                }
                .font(.caption)
                blockDetails(index)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                    .onAppear {
                        updateRouteStepIfNeeded(blocks[index].editorDragID)
                    }
            }
        }
        .padding(nested ? 5 : 13)
        .background {
            if !nested {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            ATHLTHPlanDesign.surface,
                            ATHLTHTheme.cardWarm.opacity(0.38)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
            }
        }
        .overlay {
            if !nested {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
            }
        }
        .shadow(color: ATHLTHTheme.accentDeep.opacity(nested ? 0 : 0.05),
                radius: 12, y: 5)
    }

    private func localizedBlockTitle(_ block: WorkoutTemplateBlock) -> String {
        if block.kind == .run && !block.isActiveRecovery &&
            (block.groupKind == .intervals ||
             (block.resolvedPhase == .warmup || block.resolvedPhase == .cooldown) &&
                ATHLTHWorkoutNameSuggestion.cardioPhaseTitle(block) != nil),
           let match = exerciseLibrary.entryForWorkoutArtwork(block) {
            return exerciseLibrary.libraryRowName(match)
        }
        guard block.kind == .exercise else {
            let normalized = ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
            return ATHLTHWorkoutNameSuggestion.cardioPhaseTitle(normalized) ?? normalized.title
        }
        if let match = exerciseLibrary.entryForWorkoutArtwork(block) {
            return exerciseLibrary.libraryRowName(match)
        }
        return ATHLTHLocalization.isNorwegian
            ? ATHLTHExerciseNameLocalization.norwegianName(for: block.title)
            : block.title
    }

    @ViewBuilder
    private func blockArtwork(_ block: WorkoutTemplateBlock, size: CGFloat) -> some View {
        if let index = blocks.firstIndex(where: { $0.editorDragID == block.editorDragID }),
           let route = routeForRunBlock(index) {
            ATHLTHWorkoutRouteThumbnail(route: route, size: size)
        } else if block.routeID != nil {
            Image(systemName: "map")
                .foregroundStyle(studioInk.opacity(0.82))
                .frame(width: size, height: size)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
        } else if let match = exerciseLibrary.entryForWorkoutArtwork(block) {
            ExerciseArtwork(entry: match, size: size).equatable()
        } else if block.kind == .run,
                  (block.title.localizedCaseInsensitiveContains("mølle") ||
                   block.title.localizedCaseInsensitiveContains("treadmill")) {
            Image("TreadmillRecentCardHero")
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 11))
        } else {
            let icon = block.wellnessKind?.symbol ?? (block.kind == .run
                ? ((block.cardioActivity == .walking)
                    ? "figure.walk" : "figure.run")
                : block.kind.systemImage)
            Image(systemName: icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(studioInk.opacity(0.82))
                .frame(width: size, height: size)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 11))
        }
    }

    private func routeForRunBlock(_ index: Int) -> TrainingRoute? {
        guard blocks.indices.contains(index) else { return nil }
        let title = session.workoutRoute(selectedRouteID)?.title
        guard let routeID = ATHLTHPlannedRoutePreviewPolicy.routeID(
            for: blocks[index], in: blocks, selectedRouteID: selectedRouteID, routeTitle: title
        ) else { return nil }
        return session.savedRoutes.first { $0.id == routeID || $0.sharedSourceRouteID == routeID }
            ?? session.workoutRoute(routeID)
    }

    private func updateRouteStepIfNeeded(_ id: UUID) {
        guard let index = blocks.firstIndex(where: { $0.editorDragID == id }),
              let route = routeForRunBlock(index),
              route.distanceKilometers.isFinite,
              route.distanceKilometers > 0 else { return }
        let updated = ATHLTHPlannedRoutePreviewPolicy.lockingRoute(
            blocks[index], id: route.id, distanceMeters: route.distanceKilometers * 1_000
        )
        if blocks[index] != updated { blocks[index] = updated }
        if usesDirectTrainTogetherSetup { synchronizeRunningEnvironment() }
    }

    @ViewBuilder
    private func compactExerciseInformation(_ block: WorkoutTemplateBlock, showsExerciseIdentity: Bool = true) -> some View {
        if let entry = exerciseLibrary.entryForWorkoutArtwork(block) {
            ATHLTHStudioExerciseInfoRow(
                entry: entry, showsExerciseIdentity: showsExerciseIdentity,
                fallbackDescription: ATHLTHWorkoutStepGuidance.detail(for: block, in: blocks).instructions)
        }
    }

    private func studioStepSummary(_ index: Int) -> some View {
        let block = blocks[index]
        let route = routeForRunBlock(index)
        let isRoute = route != nil || block.routeID != nil
        let guidance = ATHLTHWorkoutStepGuidance.detail(for: block, in: blocks)
        let entry = isRoute ? nil : exerciseLibrary.entryForWorkoutArtwork(block)
        // An exercise is described under "Slik gjør du øvelsen", not in the card.
        let describedBelow = !block.isRestOrActiveRecovery && (block.kind == .run || block.kind == .exercise)
        let title = route?.title ?? localizedBlockTitle(block)
        let category = isRoute ? tr("Route", "Rute") : block.groupKind?.title ?? tr("Exercise", "Øvelse")
        var seenMuscles = Set<String>()
        let primaryMuscles = (entry?.exercise.primaryMuscles.map { exerciseLibrary.localizedBodyPartTitle($0) } ?? [])
            .filter { seenMuscles.insert($0).inserted }
        let muscle = block.kind == .exercise
            ? (primaryMuscles.isEmpty ? (entry?.bodyPart).map { exerciseLibrary.localizedBodyPartTitle($0) } : primaryMuscles.joined(separator: " · "))
            : nil
        let equipment = block.kind == .exercise ? entry?.exercise.equipment.map { exerciseLibrary.localizedEquipmentTitle($0) }.joined(separator: " · ") : nil
        return VStack(alignment: .leading, spacing: 10) {
            ATHLTHWorkoutContentCard(
                title: title,
                category: block.resolvedPhase.title + " · " + category,
                context: guidance.context != block.title &&
                    guidance.context != ATHLTHWorkoutNameSuggestion.displayStepTitle(block) &&
                    guidance.context != title ? guidance.context : nil,
                summary: isRoute ? tr("Follow the entire selected route.", "Følg hele den valgte ruten.")
                    : (describedBelow ? nil : guidance.instructions),
                metrics: ATHLTHWorkoutContentMetric.steps(
                    block, routeDistance: route.map { $0.distanceKilometers * 1_000 },
                    isRoute: isRoute, zone: guidance.zone, route: route,
                    muscle: muscle, equipment: equipment
                ), route: route, step: block,
                titleText: block.kind == .run && !isRoute && !block.isRestOrActiveRecovery
                    ? Binding(
                        get: { blocks.indices.contains(index) ? blocks[index].title : "" },
                        set: { if blocks.indices.contains(index) { blocks[index].title = $0 } })
                    : nil,
                metricControls: stepSummaryControls(index, isRoute: isRoute)
            ) {
                blockArtwork(block, size: 88)
            }
            if !editorDestination.isShared && (block.kind == .run || block.kind == .exercise) {
                ATHLTHWorkoutPersonalReferenceCard(blocks: [block], stepDetails: true, route: route)
            }
        }
    }

    /// Environment and distance are changed where the summary shows them.
    private func stepSummaryControls(_ index: Int, isRoute: Bool) -> [String: AnyView] {
        let block = blocks[index]
        guard block.kind == .run, !isRoute else { return [:] }
        var controls: [String: AnyView] = [:]
        if !ATHLTHRunningLibraryExerciseAdapter.isHill(block) && !ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) {
            let indoor = block.isIndoor == true
            controls["environment"] = AnyView(
                Menu {
                    ForEach([false, true], id: \.self) { choice in
                        Button {
                            guard blocks.indices.contains(index) else { return }
                            blocks[index] = ATHLTHPlannedRunStepEditor.applyingIndoor(choice, to: blocks[index])
                            runStepEnvironmentChanged(choice, stepID: block.editorDragID)
                        } label: {
                            Label(choice ? tr("Indoor", "Inne") : tr("Outdoor", "Ute"),
                                  systemImage: indoor == choice ? "checkmark" : choice ? "house" : "tree")
                        }
                    }
                } label: {
                    ATHLTHStepMetricLabel(value: indoor ? tr("Indoor", "Inne") : tr("Outdoor", "Ute"),
                                          title: tr("Environment", "Miljø"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-run-step-environment")
            )
        }
        if let meters = block.distanceMeters, meters > 0 {
            let distanceTitle = tr("Distance", "Distanse")
            controls["distance"] = AnyView(
                ATHLTHStepDistanceUnitMenu { unit in
                    ATHLTHStepMetricLabel(value: unit.text(meters: meters), title: distanceTitle)
                }
            )
        }
        return controls
    }

    private func runStepEnvironmentChanged(_ indoor: Bool, stepID: UUID) {
        manualEnvironmentStepIDs.insert(stepID)
        if indoor && !blocks.contains(where: { $0.kind == .run && $0.isIndoor != true }) {
            selectedRouteID = nil
        }
        let cardio = blocks.filter { $0.kind == .run }
        if !usesDirectTrainTogetherSetup && !environmentChosenManually {
            if cardio.allSatisfy({ $0.isIndoor == true }) { studioBasicRunEnvironment = .indoor }
            else if cardio.allSatisfy({ $0.isIndoor != true }) { studioBasicRunEnvironment = .outdoor }
        }
    }

    @ViewBuilder
    private func blockDetails(_ index: Int, inlineInspector: Bool = false, summaryHeader: Bool = false) -> some View {
        let block = blocks[index]
        let combinesRunHeader = inlineInspector && !summaryHeader && block.kind == .run && !block.isRestOrActiveRecovery
        if routeForRunBlock(index) == nil && block.routeID == nil && !block.isRestOrActiveRecovery && !combinesRunHeader {
            if summaryHeader && exerciseLibrary.entryForWorkoutArtwork(block) == nil && (block.kind == .run || block.kind == .exercise) {
                DisclosureGroup(tr("How to perform", "Slik gjør du øvelsen")) {
                    Text(ATHLTHWorkoutStepGuidance.detail(for: block, in: blocks).instructions)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote.weight(.medium))
                .tint(studioAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .athlthPlanCard(radius: 12)
            } else {
                compactExerciseInformation(block, showsExerciseIdentity: !inlineInspector && !summaryHeader)
            }
        }
        if block.isRestOrActiveRecovery {
            Picker(tr("Recovery type", "Pausetype"), selection: Binding<Bool>(
                get: { blocks[index].isActiveRecovery },
                set: { active in
                    blocks[index] = ATHLTHActiveRecovery.convert(blocks[index], active: active)
                }
            )) {
                Text(tr("Rest", "Hvile")).tag(false)
                Text(tr("Active recovery", "Aktiv pause")).tag(true)
            }
            .pickerStyle(.segmented)
            Text(tr(
                "Active recovery defaults to walking. Choose an activity and adjust time and HR zone below.",
                "Aktiv pause bruker Gå som standard. Velg øvelse og juster tid og pulssone nedenfor."
            ))
            .font(.caption)
            .foregroundStyle(studioInk.opacity(0.65))
        }
        switch block.kind {
            case .run:
                ATHLTHPlannedRunStepEditor(
                    block: $blocks[index],
                    routeDistanceMeters: routeForRunBlock(index).flatMap { route in
                        route.distanceKilometers.isFinite && route.distanceKilometers > 0
                            ? route.distanceKilometers * 1_000 : nil
                    },
                    onEnvironmentChange: { indoor in
                        runStepEnvironmentChanged(indoor, stepID: block.editorDragID)
                    },
                    environmentLocked: block.routeID != nil,
                     headerArtwork: combinesRunHeader ? AnyView(blockArtwork(block, size: 68).accessibilityHidden(true)) : nil,
                    headerGuidance: combinesRunHeader && block.routeID == nil ? AnyView(compactExerciseInformation(block, showsExerciseIdentity: false)) : nil,
                    showsSummaryIdentity: summaryHeader,
                    identityInHeader: summaryHeader && block.routeID == nil &&
                        routeForRunBlock(index) == nil && !block.isRestOrActiveRecovery,
                    environmentInHeader: summaryHeader
                )
            case .exercise:
                // Sets, reps, load, rest and timing share one targets panel below.
                EmptyView()
            case .rest:
                durationEntryEditor(index)

            case .note:
                TextField(tr("Activity", "Aktivitet"), text: Binding(
                    get: { blocks[index].title },
                    set: { blocks[index].title = $0 }
                ))
                .font(.subheadline)
                durationEntryEditor(index)
                TextField(tr("Guidance (optional)", "Veiledning (valgfritt)"),
                    text: Binding(
                        get: { blocks[index].notes ?? "" },
                        set: { blocks[index].notes = $0.isEmpty ? nil : $0 }
                    ), axis: .vertical)
                    .font(.caption)
            }

            // Pauses and other timed steps. Run and walk have it in their own
            // editor; strength sets follow the strength workout instead.
            if block.kind != .run && block.setCount == nil && (block.durationSeconds ?? 0) > 0 {
                ATHLTHStepAdvancePicker(
                    block: $blocks[index],
                    defaultsToManual: blocks[index].isRestOrActiveRecovery &&
                        blocks.contains { $0.kind == .exercise }
                )
                    .padding(14)
                    .athlthPlanCard(radius: 18)
            }

            if block.kind != .rest && block.kind != .run {
                let snapshot = block.kind == .exercise
                    ? (block.exerciseSnapshot ?? ATHLTHExerciseReferenceResolver.resolve(block, in: exerciseLibrary.selectableExercises)?.exercise.snapshot)
                    : nil
                ATHLTHPlannedIntensityEditor(
                    block: $blocks[index], showsStructure: block.kind == .exercise,
                    usesResistanceLevel: snapshot?.defaultStrengthLoadKind == .resistanceLevel,
                    isBodyweight: snapshot.map { ExerciseLibraryStore.usesOnlyBodyweight($0.equipment) } ?? false
                )
            }
            // The sheet has these behind its extras icon; the other editors
            // have no icon of their own.
            if (inlineInspector || !summaryHeader) && !ATHLTHAssessmentMethod.available(for: block).isEmpty {
                ATHLTHAssessmentMethodPicker(
                    selection: Binding(
                        get: { blocks[index].assessmentMethod },
                        set: { selected in
                            blocks[index].assessmentMethod =
                                ATHLTHAssessmentMethod.normalized(
                                    selected, for: blocks[index]
                                )
                            if selected == nil {
                                blocks[index].assessmentScope = nil
                            } else if blocks[index].assessmentScope == nil {
                                blocks[index].assessmentScope = ATHLTHAssessmentScope()
                            }
                        }
                    ),
                    available: ATHLTHAssessmentMethod.available(for: block)
                )
                if blocks[index].assessmentMethod != nil {
                    ATHLTHAssessmentScopeEditor(
                        blocks: $blocks, anchorIndex: index
                    )
                }
            }
    }

    private func pickerRow(
        _ name: String, icon: String, action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 30)
                Text(name)
                    .font(.system(size: 16, weight: .medium))
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(studioInk.opacity(0.45))
            }
            .foregroundStyle(studioInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var blockPickerTrainingFormRows: some View {
        if !addingOtherRunningContent || initialActivity == .strength {
            pickerRow(WorkoutBlockGroupKind.intervals.title, icon: WorkoutBlockGroupKind.intervals.symbol) {
                createIntervals()
                showingBlockPicker = false
            }
        }
        if mayInsertStrengthModes && !(addingOtherRunningContent && initialActivity == .strength) {
            ForEach([WorkoutBlockGroupKind.superset, .circuit, .emom, .amrap, .dropSet], id: \.self) { kind in
                pickerRow(kind.title, icon: kind.symbol) {
                    pendingExerciseChoice = kind
                    showingBlockPicker = false
                }
            }
        }
    }

    private var blockPickerSheet: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        Color.clear.frame(height: 1).id("picker-top")
                        if blockPickerPage.formatsOnly {
                            dedicatedFormatPickerRows
                        } else {
                        if !addingOtherRunningContent {
                            pickerRow(tr("Running", "Løping"), icon: "figure.run") {
                                addRunBlock(activity: .running)
                                showingBlockPicker = false
                            }
                        }
                        pickerRow(tr("Walking", "Gå"), icon: "figure.walk") {
                            addRunBlock(activity: .walking)
                            showingBlockPicker = false
                        }
                        pickerRow(tr("Cycling", "Sykling"), icon: "bicycle") {
                            addCyclingBlock()
                            showingBlockPicker = false
                        }
                        pickerRow("Yoga", icon: "figure.yoga") {
                            addWellnessBlock(.yoga)
                            showingBlockPicker = false
                        }
                        pickerRow(tr("Meditation", "Meditasjon"), icon: "sparkles") {
                            addWellnessBlock(.meditation)
                            showingBlockPicker = false
                        }
                        Divider().padding(.vertical, 10)
                        pickerRow(addingOtherRunningContent ? (initialActivity == .strength ? tr("Running exercise", "Løpeøvelse") : tr("Strength exercise", "Styrkeøvelse")) : tr("Exercise", "Øvelse"), icon: "dumbbell.fill") {
                            pendingStandaloneExercise = true
                            showingBlockPicker = false
                        }
                        pickerRow(addingOtherRunningContent ? tr("Other workout", "Annen treningsøkt") : tr("Workout", "Treningsøkt"), icon: "rectangle.stack") {
                            pendingSavedWorkoutPicker = true
                            showingBlockPicker = false
                        }
                        Divider().padding(.vertical, 10)
                        if addingOtherRunningContent && initialActivity != .strength {
                            pickerRow(tr("Free strength training", "Fri styrketrening"), icon: "dumbbell") {
                                addFreeStrengthBlock(in: selectedPhase)
                                showingBlockPicker = false
                            }
                        }
                        if studioAdvanced {
                            blockPickerTrainingFormRows
                        } else {
                            DisclosureGroup(isExpanded: $showingPickerTrainingForms) {
                                blockPickerTrainingFormRows
                            } label: {
                                Label(tr("Format", "Format"), systemImage: "square.stack.3d.up")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(studioInk)
                                    .padding(.vertical, 12)
                            }
                            .padding(.horizontal, 16)
                            .tint(studioAccent)
                            .accessibilityIdentifier("athlth-block-picker-training-forms")
                        }
                        if !addingOtherRunningContent {
                            pickerRow(tr("Rest", "Pause"), icon: "pause.fill") {
                                addRestBlock()
                                showingBlockPicker = false
                            }
                        }
                        pickerRow(tr("Stretching", "Uttøying"), icon: "figure.flexibility") {
                            addWellnessBlock(.stretching)
                            showingBlockPicker = false
                        }
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .onAppear {
                    proxy.scrollTo("picker-top", anchor: .top)
                }
            }
            .background(studioBackground.ignoresSafeArea())
            .navigationTitle(blockPickerPage == .formats ? tr("Format", "Format") :
                blockPickerPage == .intervalPresets ? tr("Interval presets", "Intervallmaler") :
                addingOtherRunningContent ? tr("Add other", "Legg til annet") : tr("Add block", "Legg til blokk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if blockPickerPage.formatsOnly { ATHLTHWorkoutFormatHeader() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    if blockPickerPage == .intervalPresets {
                        Button(tr("Back", "Tilbake")) { blockPickerPage = .formats }
                    } else {
                        Button(tr("Close", "Lukk")) { showingBlockPicker = false }
                    }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var dedicatedFormatPickerRows: some View {
        VStack(spacing: 13) {
            ForEach(ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: mayInsertStrengthModes), id: \.self) { kind in
                ATHLTHWorkoutFormatRow(kind: kind) {
                    guard pendingFormatChoice == nil else { return }
                    pendingFormatChoice = kind
                    showingBlockPicker = false
                }
            }
        }
    }

    @inline(never)
    private func chooseWorkoutFormat(_ kind: WorkoutBlockGroupKind, phase: WorkoutPhaseKind) {
        guard ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: mayInsertStrengthModes).contains(kind) else { return }
        selectedPhase = phase
        switch kind {
        case .intervals:
            let seed = intervalSeed(in: phase)
            guard let id = seed.first?.groupID else { return }
            let recipe = ATHLTHIntervalGroupEditing.individualSteps(
                in: seed, groupID: id, keepingEditableGroup: true) ?? seed
            let draft = ATHLTHPendingIntervalFormatDraft(id: id, phase: phase, recipe: recipe)
            pendingIntervalFormat = draft
            newIntervalFormat = draft
            persistWorkoutDraft()
        case .superset:
            configuringStrengthFormat = true
            createSuperset()
        case .circuit:
            configuringStrengthFormat = true
            createCircuit()
        case .emom, .amrap, .dropSet:
            configuringStrengthFormat = true
            createStrengthMode(kind)
        }
    }

    private func intervalFormatEditor(_ draft: ATHLTHPendingIntervalFormatDraft) -> some View {
        ATHLTHIntervalGroupAdjustmentView(
            groupID: draft.id,
            blocks: draft.recipe,
            availableBlockCapacity: max(0, ATHLTHIntervalRecipeEditing.maximumEditableBlocks - blocks.count),
            onDraftChange: { recipe in
                guard pendingIntervalFormat?.id == draft.id else { return }
                pendingIntervalFormat = ATHLTHPendingIntervalFormatDraft(
                    id: draft.id, phase: draft.phase, recipe: recipe
                )
                scheduleWorkoutDraftCheckpoint()
            },
            onCancel: { discardIntervalFormat(id: draft.id) }
        ) { recipe in
            guard pendingIntervalFormat?.id == draft.id, !recipe.isEmpty else { return }
            discardIntervalFormat(id: draft.id, persist: false)
            let linked = ATHLTHIntervalCardioExercise.bindingMissingReferences(
                recipe, entries: exerciseLibrary.selectableExercises)
            blocks = ATHLTHWorkoutPhasePlacement.insertingRecipe(
                linked.map(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment), into: blocks, destination: draft.phase)
            studioVisiblePhases.insert(draft.phase)
            selectedPhase = draft.phase
            persistWorkoutDraft()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func discardIntervalFormat(id: UUID, persist: Bool = true) {
        guard pendingIntervalFormat?.id == id else { return }
        pendingIntervalFormat = nil
        if resumeAuxiliarySheetAfterWake == ATHLTHPendingIntervalFormatDraft.presentationKey {
            resumeAuxiliarySheetAfterWake = nil
        }
        if persist { persistWorkoutDraft() }
    }

    private func discardDismissedIntervalFormat() {
        // A background dismissal is not a user cancellation.
        guard scenePhase == .active, newIntervalFormat == nil,
              resumeAuxiliarySheetAfterWake != ATHLTHPendingIntervalFormatDraft.presentationKey,
              let id = pendingIntervalFormat?.id else { return }
        discardIntervalFormat(id: id)
    }

    private var copyPickerSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Button {
                        copyWeekIndex = max(0, copyWeekIndex - 1)
                    } label: { Image(systemName: "chevron.left").frame(width: 42, height: 42) }
                    .disabled(copyWeekIndex == 0)
                    Spacer()
                    Text(tr("Week", "Uke") + " \(copyWeekIndex + 1)")
                        .font(.headline)
                    Spacer()
                    Button {
                        copyWeekIndex = min(maxCopyWeekIndex, copyWeekIndex + 1)
                    } label: { Image(systemName: "chevron.right").frame(width: 42, height: 42) }
                    .disabled(copyWeekIndex >= maxCopyWeekIndex)
                }
                .padding(.horizontal, 12)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            Color.clear.frame(height: 1).id("copy-top")
                            ForEach(planCopyDays.filter {
                                $0.weekIndex == copyWeekIndex
                            }) { option in
                                let selected = selectedCopyDayIDs.contains(option.id)
                                Button {
                                    if selected {
                                        selectedCopyDayIDs.remove(option.id)
                                    } else {
                                        selectedCopyDayIDs.insert(option.id)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(option.date.formatted(.dateTime.weekday(.wide)))
                                                .font(.subheadline.weight(.semibold))
                                            Text(option.date.formatted(.dateTime.day().month(.wide)) +
                                                 (option.isSource ? " · " + tr("Original", "Original") :
                                                  option.hasWorkout ? " · " +
                                                  tr("Has a workout", "Har allerede økt") : ""))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .foregroundStyle(studioInk)
                                    .padding(14)
                                    .background(selected ? ATHLTHPlanDesign.selectedSurface
                                                : ATHLTHPlanDesign.surface,
                                                in: RoundedRectangle(cornerRadius: 14))
                                }
                                .disabled(option.isSource)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                    }
                    .onChange(of: copyWeekIndex) { _, _ in
                        proxy.scrollTo("copy-top", anchor: .top)
                    }
                    .onAppear { proxy.scrollTo("copy-top", anchor: .top) }
                }
                Text(tr("Existing workouts are kept. Save the original workout when you return.",
                        "Eksisterende økter beholdes. Husk å lagre originaløkten når du kommer tilbake."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                Button {
                    guard canSave else { return }
                    pendingCopyDayIDs = selectedCopyDayIDs
                    selectedCopyDayIDs.removeAll()
                    actionNotice = tr(
                        "Copy destinations are ready; save to apply them.",
                        "Dagene er valgt. Lagre økten for å kopiere."
                    )
                    showingCopyPicker = false
                } label: {
                    Text(tr("Copy to selected days", "Kopier til valgte dager") +
                         " (\(selectedCopyDayIDs.count))")
                        .frame(maxWidth: .infinity, minHeight: 51)
                }
                .buttonStyle(.borderedProminent)
                .tint(studioAccent)
                .disabled(selectedCopyDayIDs.isEmpty || !canSave)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .navigationTitle(tr("Copy workout", "Kopier økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { showingCopyPicker = false }
                }
            }
        }
        .presentationDetents([.large])
    }

    private var maxCopyWeekIndex: Int {
        planCopyDays.map(\.weekIndex).max() ?? 0
    }

    /// Plan chips route to the actual timeline composer, not merely a
    /// generic workout editor. No change is persisted until Save.
    private func applyInitialQuickAdd(_ choice: String) {
        switch choice {
        case "running": addRunBlock(activity: .running)
        case "walking": addRunBlock(activity: .walking)
        case "cycling": addCyclingBlock()
        case "yoga": addWellnessBlock(.yoga)
        case "meditation": addWellnessBlock(.meditation)
        case "exercise": openExercisePicker()
        case "workout":
            savedWorkoutActivityScope = .primary(for: initialActivity)
            showingSavedWorkoutPicker = true
        case "interval": createIntervals()
        case "superset": createSuperset()
        case "circuit": createCircuit()
        case "emom": createStrengthMode(.emom)
        case "amrap": createStrengthMode(.amrap)
        case "dropset": createStrengthMode(.dropSet)
        case "rest": addRestBlock()
        case "active_recovery": addActiveRecoveryBlock()
        case "stretching": addWellnessBlock(.stretching)
        default: showingBlockPicker = true
        }
    }

    private func addCyclingBlock() {
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: .note,
            title: tr("Cycling", "Sykling"),
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: selectedPhase == .main ? 1800 : 600,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: selectedPhase
        )
        block.activityTag = "cycling"
        insertBlock(block, toGroup: nil)
    }

    private func appendSavedWorkout(_ workout: PlannedSession, coachEnvironment: RunEnvironment? = nil, replacingExisting: Bool = false) {
        // Read either current workoutBlocks or the legacy running/strength
        // recipe; an older library workout must never insert zero exercises.
        let source = libraryImportRecipe(workout)
        guard !source.isEmpty,
              allowsMixedRunningContent || ATHLTHStrengthModeAvailability.canImport(
                  source, initialActivity: initialActivity,
                  containsStrength: hasStrength
              )
        else {
            actionNotice = tr("This workout cannot be added here.", "Denne treningsøkten kan ikke legges til her.")
            return
        }
        let wasEmpty = blocks.isEmpty || replacingExisting
        if replacingExisting {
            blocks = []
            selectedRouteID = nil
            studioVisiblePhases = []
        }
        if let coachEnvironment, usesDirectTrainTogetherSetup, !environmentChosenManually {
            studioBasicRunEnvironment = coachEnvironment
        }
        blocks = ATHLTHWorkoutPhasePlacement.importingWorkout(
            source.map { preparedEnvironmentBlock(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment($0)) }, into: blocks)
        if coachEnvironment != nil && usesDirectTrainTogetherSetup {
            synchronizeRunningEnvironment()
        }
        studioBasicOwnedBlockIDs.removeAll()
        studioVisiblePhases.formUnion(blocks.map(\.resolvedPhase))
        if wasEmpty {
            title = workout.title
            selectedPhase = blocks.first?.resolvedPhase ?? .main
            selectedRouteID = workout.routeID
        }
        manualDurationMinutes = nil
        durationInputText = ""
        studioBasicRunMode = ATHLTHBasicFreeRunPolicy.initialMode(blocks: blocks, routeID: selectedRouteID)
        studioBasicWorkoutTitle = wasEmpty ? workout.title : nil
        savedToMyWorkouts = false
        // Flush immediately after importing a library recipe; the user may
        // close the app before the next SwiftUI onChange/scene callback.
        releaseTripWarmupIfStrengthCannotCarryIt()
        persistWorkoutDraft()
    }

    private func libraryBoundSnapshot(id: UUID? = nil) -> PlannedSession? {
        var workout = workoutSnapshot(id: id)
        let report = ATHLTHWorkoutExerciseBinding.bind(
            &workout, library: exerciseLibrary.allExercises
        )
        guard report.isReady else {
            actionNotice = tr(
                "Choose library exercises before saving: ",
                "Velg øvelser fra biblioteket før du lagrer: "
            ) + report.unresolved.prefix(4).joined(separator: ", ")
            return nil
        }
        return workout
    }

    private func saveToMyWorkouts(asNew: Bool = false) {
        actionNotice = nil
        guard canSave, let snapshot = libraryBoundSnapshot() else { return }
        // A plan or a target adjustment of a published workout is never a
        // new personal recipe with the same name.
        guard !session.isPublishedWorkoutName(snapshot.title) else {
            actionNotice = tr(
                "This workout already exists in the library. Personal targets belong to the original. Use a different name for a new workout.",
                "Økten finnes allerede i biblioteket. Personlige mål hører til originaløkten. Bruk et annet navn for en ny økt."
            )
            return
        }
        if let savedTemplateID, !asNew,
           session.updateSavedWorkoutTemplate(snapshot, id: savedTemplateID) {
            savedToMyWorkouts = true
            actionNotice = tr("Updated in My workouts", "Oppdatert i Mine økter")
        } else {
            savedTemplateID = session.saveSharedWorkout(snapshot)
            savedToMyWorkouts = true
            actionNotice = tr("Saved in My workouts", "Lagret i Mine økter")
        }
    }

    private var routeSection: some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(tr("Route", "Rute"), systemImage: "map")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker(tr("Route", "Rute"), selection: $selectedRouteID) {
                        Text(tr("No route", "Ingen rute")).tag(nil as UUID?)
                        ForEach(session.routeChoices(including: selectedRouteID)) { route in
                            Text(route.title).tag(route.id as UUID?)
                        }
                    }
                    .labelsHidden()
                }
                Text(tr("One optional route for outdoor running and walking blocks.",
                        "Én valgfri rute for utendørs løpe- og gåblokker."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                NavigationLink {
                    RunRouteBuilderView(onSavedRoute: { route in
                        session.holdWorkoutRoute(route)
                        selectedRouteID = route.id
                    }, selectsRouteForWorkout: true, savingRouteIsOptional: true)
                } label: {
                    Label(tr("Create a new route", "Opprett ny rute"),
                          systemImage: "map.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(studioAccent)
                }
            }
        }
    }

    private var compactLibrarySaveButton: some View {
        Button {
            saveToMyWorkouts()
            persistWorkoutDraft()
        } label: {
            Image(systemName: savedToMyWorkouts
                  ? "checkmark.circle.fill" : "square.and.arrow.down")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(studioAccent)
                .frame(width: 44, height: 44)
                .background((usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface), in: Circle())
                .contentShape(Circle())
                .opacity(canSave && !blocks.isEmpty && !savedToMyWorkouts ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!canSave || blocks.isEmpty || savedToMyWorkouts || onSaveSharedRevision != nil)
        .accessibilityLabel(savedToMyWorkouts
            ? tr("Saved in My Workouts", "Lagret i mine økter")
            : savedTemplateID == nil
                ? tr("Save workout", "Lagre treningsøkt")
                : tr("Update saved workout", "Oppdater lagret økt"))
        .accessibilityHint(tr(
            "Save a reusable workout without leaving this plan",
            "Lagre en treningsøkt i biblioteket uten å forlate planen"
        ))
        .accessibilityIdentifier("athlth-ipad-plan-workout-library-save")
    }

    private var reviewFooterAction: some View {
        Button {
            showingWorkoutReview = true
        } label: {
            Label(tr("Review workout", "Se gjennom økten"), systemImage: "eye")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Preview every step before saving", "Forhåndsvis alle deløktene før lagring"))
    }

    private var libraryFooterAction: some View {
        Button {
            saveToMyWorkouts()
            persistWorkoutDraft()
        } label: {
            Label(
                savedToMyWorkouts ? tr("Saved", "Lagret") :
                    savedTemplateID == nil ? tr("Save workout", "Lagre treningsøkt") :
                    tr("Update workout", "Oppdater økt"),
                systemImage: savedToMyWorkouts ? "checkmark.circle.fill" : "square.and.arrow.down"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.primaryText)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(canSave && !savedToMyWorkouts ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!canSave || savedToMyWorkouts)
        .accessibilityHint(tr("Save a reusable workout in your library", "Lagre en gjenbrukbar treningsøkt i biblioteket"))
    }

    // The plan owns the day navigation. Use the identical save validation
    // and callback; a failed save never changes the selected date.
    private func navigatePlanDay(_ direction: Int) {
        guard let planDayNavigation else { return }
        if canSave {
            saveWorkout(afterPlanSave: { planDayNavigation(direction) })
        } else if blocks.isEmpty {
            // An unplanned/rest date has no executable workout to save.
            // Keep any unfinished settings in its date-specific draft.
            persistWorkoutDraft()
            planDayNavigation(direction)
        } else {
            actionNotice = tr("Complete the workout before changing day.", "Fullfør økten før du bytter dag.")
        }
    }

    private var planDayNavigationBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button { navigatePlanDay(-1) } label: {
                    Label(tr("Previous day", "Forrige dag"), systemImage: "arrow.left")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(!planHasPreviousDay)
                Button { navigatePlanDay(1) } label: {
                    Label(tr("Next day", "Neste dag"), systemImage: "arrow.right")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(!planHasNextDay)
            }
            Button { navigatePlanDay(0) } label: {
                Label(tr("Go to summary", "Gå til sammendrag"), systemImage: "list.bullet.rectangle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(studioAccent)
        .buttonStyle(.bordered)
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            if let actionNotice {
                Label(actionNotice, systemImage: "info.circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(studioAccent)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background((usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("athlth-focused-workout-save-notice")
                    .accessibilityAddTraits(.updatesFrequently)
            }
            let canReview = !compactPlanWorkoutSettings && !blocks.isEmpty
            let canSaveCopy = !compactPlanWorkoutSettings && editorDestination.canSaveLibraryCopy && !blocks.isEmpty
            if canReview || canSaveCopy {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        if canReview { reviewFooterAction }
                        if canReview && canSaveCopy {
                            Rectangle().fill(ATHLTHTheme.planGoldRule)
                                .frame(width: 1, height: 24)
                        }
                        if canSaveCopy { libraryFooterAction }
                    }
                    VStack(spacing: 0) {
                        if canReview { reviewFooterAction }
                        if canReview && canSaveCopy { Divider() }
                        if canSaveCopy { libraryFooterAction }
                    }
                }
                .padding(3)
                .background(ATHLTHTheme.planPaleGold.opacity(0.26), in: RoundedRectangle(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15)
                        .strokeBorder(ATHLTHTheme.planGoldRule, lineWidth: 0.8)
                }
                .padding(.bottom, 5)
            }

            saveIssueHint
            HStack(spacing: 10) {
                Button {
                    saveWorkout()
                } label: {
                    Label(inlineFriendPlan.hasFriends && onInvitePlannedFriend != nil
                        ? tr("Invite and open lobby", "Inviter og åpne lobby")
                        : (saveButtonTitle ?? (editorDestination == .library
                            ? tr("Save workout", "Lagre treningsøkt")
                            : tr("Save and continue", "Lagre og gå videre"))),
                          systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.onPremiumAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(ATHLTHTheme.premiumGold,
                                    in: RoundedRectangle(cornerRadius: ATHLTHPlanDesign.fieldRadius))
                        .opacity(canSave ? 1 : 0.48)
                }
                .disabled(!canSave || collaborationInviteSending)
            }
            overviewCoachActions
                .padding(.top, -4)
            if planDayNavigation != nil {
                planDayNavigationBar
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .frame(maxWidth: studioFullscreenEditing ? 1010 : .infinity)
        .frame(maxWidth: .infinity)
        .background {
            // Cover the home-indicator area too, so cards never show below the bar.
            Group {
                // Solid: blurring the cards behind it cost time in every frame.
                if usesAdvancedColors { ATHLTHAdvancedWorkoutPalette.canvas } else { studioBackground }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            (usesAdvancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline).frame(height: 1)
        }
    }

    private func openExercisePicker(for groupID: UUID? = nil) {
        exerciseTargetGroupID = groupID
        pendingNewGroupKind = nil
        if let groupID,
           let first = blocks.first(where: { $0.groupID == groupID }),
           let kind = first.groupKind, kind.isStrengthGroup {
            pendingNewGroupKind = kind
            formatPickerRounds = min(20, max(1, first.groupRounds ?? (kind == .emom ? 10 : 3)))
            formatPickerClock = first.groupClockSeconds ?? (kind == .amrap ? 720 : 60)
        }
        // A running workout must never open the strength/equipment catalog.
        if groupID == nil && (initialActivity == .running || initialActivity == .walking) {
            combinedCardioPicker = false
            cardioPickerWalking = nil
            showingRunningExercisePicker = true
        } else {
            showingExercisePicker = true
        }
    }

    private func appendRunningExerciseBlocks(_ selected: [WorkoutTemplateBlock]) {
        guard !selected.isEmpty else { return }
        if !studioAdvanced &&
           initialActivity == .running {
            // Picking a structured run replaces ONLY the empty Free Run
            // placeholder, never an athlete-authored interval prescription.
            if ATHLTHBasicFreeRunPolicy.isFreeRunning(blocks) {
                blocks.removeAll()
                studioBasicOwnedBlockIDs.removeAll()
            }
            studioBasicRunMode = .structured
        }
        let destination = selectedPhase
        // The actual inserted blocks define their phase; opening or closing
        // a picker must not create an empty category.
        // The picker already returns an ordered, editable recipe. Insert
        // every effort and its recovery as one atomic sequence in the
        // selected section, irrespective of each block's source phase.
        let inserted = selected.map { preparedEnvironmentBlock(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment($0)) }
        if usesDirectTrainTogetherSetup && !environmentChosenManually && !blocks.contains(where: { $0.kind == .run }) && inserted.contains(where: { $0.kind == .run && $0.isIndoor == true && $0.treadmillInclinePercent != nil }) {
            studioBasicRunEnvironment = .indoor
        }
        blocks = ATHLTHWorkoutPhasePlacement.insertingRecipe(
            ATHLTHIntervalCardioExercise.bindingMissingReferences(
                inserted, entries: exerciseLibrary.selectableExercises),
            into: blocks, destination: destination
        )
        persistWorkoutDraft()
    }

    private func createSuperset() {
        guard mayInsertStrengthModes else { return }
        exerciseTargetGroupID = UUID()
        pendingNewGroupKind = .superset
        formatPickerRounds = 3
        showingExercisePicker = true
    }

    private func createCircuit() {
        guard mayInsertStrengthModes else { return }
        exerciseTargetGroupID = UUID()
        pendingNewGroupKind = .circuit
        formatPickerRounds = 3
        showingExercisePicker = true
    }

    private func createStrengthMode(_ mode: WorkoutBlockGroupKind) {
        guard mayInsertStrengthModes,
              [.emom, .amrap, .dropSet].contains(mode) else { return }
        exerciseTargetGroupID = UUID()
        pendingNewGroupKind = mode
        formatPickerRounds = mode == .emom ? 10 : 3
        formatPickerClock = mode == .amrap ? 720 : 60
        showingExercisePicker = true
    }

    private func createIntervals() {
        let seed = intervalSeed(in: selectedPhase)
        guard let effort = seed.first, let recovery = seed.last, let id = effort.groupID else { return }
        insertBlock(effort, toGroup: nil)
        insertBlock(recovery, toGroup: id)
    }

    private func intervalSeed(in phase: WorkoutPhaseKind) -> [WorkoutTemplateBlock] {
        ATHLTHIntervalRecipeEditing.newSeed(in: phase, walking: false,
            activeRecovery: true, entries: exerciseLibrary.selectableExercises)
    }

    /// Moving one interval effort must bring every recovery in that group.
    /// Never leave a mixed-phase group that previews differently from live.
    private func moveBlockToPhase(at index: Int, phase: WorkoutPhaseKind) {
        guard blocks.indices.contains(index) else { return }
        let selectedID = blocks[index].editorDragID
        blocks = ATHLTHWorkoutPhasePlacement.relocatingSelection(
            at: index, to: phase, in: blocks
        )
        expandedBlockIndex = blocks.firstIndex {
            $0.editorDragID == selectedID
        }
    }

    private func insertBlock(_ source: WorkoutTemplateBlock, toGroup groupID: UUID?) {
        var block = preparedEnvironmentBlock(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment(source))
        if let id = groupID,
           let first = blocks.first(where: { $0.groupID == id }) {
            block.groupID = id
            block.groupKind = first.groupKind
            block.groupRounds = first.groupRounds
            block.groupClockSeconds = first.groupClockSeconds
            block.setCount = nil
            block.restBetweenSetsSeconds = nil
        }
        if let id = groupID,
           let last = blocks.indices.last(where: { blocks[$0].groupID == id }) {
            // In strength groups the pause belongs at the end of each
            // round. Extra stations must be inserted before the pause.
            let position = block.kind == .exercise &&
                blocks[last].groupKind?.canInsertRoundPause == true &&
                blocks[last].isRestOrActiveRecovery
                ? last : last + 1
            blocks.insert(block, at: position)
            expandedBlockIndex = position
        } else {
            let position = ATHLTHWorkoutPhasePlacement.insertionIndex(
                for: block.resolvedPhase, in: blocks
            )
            blocks.insert(block, at: position)
            expandedBlockIndex = position
        }
        resequence()
        if block.kind == .exercise {
            releaseTripWarmupIfStrengthCannotCarryIt()
        }
    }

    private func addRunBlock(
        toGroup groupID: UUID? = nil,
        activity: WorkoutCardioActivity = .running
    ) {
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: .run,
            title: activity == .walking ? tr("Walking", "Gåing") : tr("Running", "Løping"),
            exerciseSlug: nil,
            distanceMeters: selectedPhase == .main ? 1_000 : nil,
            repetitions: nil,
            durationSeconds: selectedPhase == .main ? nil : 600,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: selectedPhase
        )
        block.cardioActivity = activity
        if groupID == nil && !usesDirectTrainTogetherSetup &&
            (initialActivity == .running || initialActivity == .walking) {
            // Dedicated quick-start setup is an explicit environment choice.
            block = ATHLTHWorkoutRunEnvironmentSync.applying(studioBasicRunEnvironment, to: block)
        } else if groupID == nil && activity == .running {
            block.isIndoor = false
        }
        // The plain run and walk are the library's own exercises.
        block = ATHLTHIntervalCardioExercise.bindingMissingReferences(
            [block], entries: exerciseLibrary.selectableExercises, includeOrdinaryRuns: true).first ?? block
        insertBlock(block, toGroup: groupID)
    }

    private func addWellnessBlock(_ wellness: WorkoutWellnessKind) {
        let minutes: Double = wellness == .meditation ? 5 : wellness == .yoga ? 15 : 10
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: .note, title: wellness.title,
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: minutes * 60,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: addingOtherRunningContent ? selectedPhase : (wellness == .meditation ? .recovery : selectedPhase)
        )
        block.wellnessKind = wellness
        insertBlock(block, toGroup: nil)
    }

    private func addRestBlock(toGroup groupID: UUID? = nil) {
        insertBlock(WorkoutTemplateBlock(
            sequence: 0, kind: .rest,
            title: tr("Rest", "Pause"),
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 60,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: selectedPhase
        ), toGroup: groupID)
    }

    private func addActiveRecoveryBlock(
        toGroup groupID: UUID? = nil,
        preservingSelectedPhase: Bool = false
    ) {
        let rest = WorkoutTemplateBlock(
            sequence: 0, kind: .rest, title: tr("Rest", "Pause"),
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 60,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: selectedPhase
        )
        var active = ATHLTHActiveRecovery.convert(rest, active: true)
        if let groupID,
           let member = blocks.first(where: { $0.groupID == groupID }) {
            active.phase = member.resolvedPhase
        } else {
            active.phase = preservingSelectedPhase ? selectedPhase : .recovery
        }
        let linked = ATHLTHIntervalCardioExercise.bindingMissingReferences(
            [active], entries: exerciseLibrary.selectableExercises).first ?? active
        insertBlock(linked, toGroup: groupID)
    }

    private func addFreeStrengthBlock(
        in phase: WorkoutPhaseKind,
        exerciseID: UUID? = nil
    ) {
        // A single canonical item is shared by Simple and Advanced.
        // Do not infer sets, reps or rest from ordinary strength defaults.
        let resolvedExerciseID = exerciseID ??
            exerciseLibrary.athlthCatalogExercises.first(where: {
                $0.sourceIdentifier == ATHLTHFreeStrengthRecipePolicy.sourceSlug
            })?.id
        let block = ATHLTHFreeStrengthRecipePolicy.make(
            phase: phase, exerciseID: resolvedExerciseID
        )
        insertBlock(block, toGroup: nil)
    }

    private func addExerciseBlock(_ entry: ExerciseLibraryEntry, toGroup groupID: UUID? = nil) {
        // The native free-strength entry is a 45-minute activity, not the
        // ordinary 3×10 set/repetition prescription below.
        if entry.sourceIdentifier == ATHLTHFreeStrengthRecipePolicy.sourceSlug,
           groupID == nil {
            addFreeStrengthBlock(in: selectedPhase, exerciseID: entry.id)
            return
        }
        let holdDuration = ATHLTHPlankDefaults.duration(name: entry.name, slug: entry.sourceIdentifier)
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: .exercise,
            title: entry.name,
            exerciseSlug: entry.sourceIdentifier,
            distanceMeters: nil, repetitions: holdDuration == nil ? 10 : nil,
            durationSeconds: holdDuration.map { Double($0) }, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: selectedPhase
        )
        if let groupID, let pendingNewGroupKind,
           !blocks.contains(where: { $0.groupID == groupID }) {
            block.groupID = groupID
            block.groupKind = pendingNewGroupKind
            block.groupRounds = pendingNewGroupKind == .emom ? 10
                : pendingNewGroupKind == .amrap ? 20
                : pendingNewGroupKind == .dropSet ? 1 : 3
            block.groupClockSeconds = pendingNewGroupKind == .emom ? 60
                : pendingNewGroupKind == .amrap ? 720 : nil
        } else if groupID == nil {
            block.setCount = 3
            block.restBetweenSetsSeconds = 90
        }
        block.exerciseID = entry.id
        block.exerciseSnapshot = entry.source == .custom &&
            entry.exercise.isVisibleOutsideOwnerLibrary
            ? ATHLTHExerciseReferenceResolver.shareableSnapshot(entry.exercise)
            : nil
        // A library item named Running is cardio, not a strength set.
        // Keep its original exercise reference, but use the existing run engine.
        if groupID == nil {
            block = ATHLTHRunningLibraryExerciseAdapter.adapt(block)
            if block.kind == .run {
                block = ATHLTHPlannedRunStepEditor.applyingIndoor(
                    ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block), to: block)
            }
        }
        // Apply the exercise's selected method AFTER activity adaptation:
        // a running library exercise may initially be a generic exercise.
        block.assessmentMethod = ATHLTHAssessmentMethod.normalized(
            entry.exercise.assessmentMethod, for: block
        )
        if block.groupKind == .dropSet, let id = block.groupID {
            // The first picked library exercise is the base. Each subsequent
            // stage is an explicit effort with its own planned reps/load.
            // Values are editable; never fabricate reduced weight in kg.
            block.setCount = nil
            block.repetitions = holdDuration == nil ? 10 : nil
            insertBlock(block, toGroup: nil)
            for reps in [8, 6] {
                var stage = block
                stage.groupID = nil
                stage.groupKind = nil
                stage.groupRounds = nil
                stage.groupClockSeconds = nil
                stage.editorDragID = UUID()
                stage.repetitions = holdDuration == nil ? reps : nil
                stage.setCount = nil
                insertBlock(stage, toGroup: id)
            }
        } else {
            insertBlock(block, toGroup: groupID)
        }
    }

    private func moveTimelineSection(startingAt index: Int, direction: Int) {
        let starts = timelineStarts
        guard let position = starts.firstIndex(of: index),
              starts.indices.contains(position + direction) else { return }
        var sections = starts.map { first in
            groupIndices(startingAt: first).map { blocks[$0] }
        }
        sections.swapAt(position, position + direction)
        blocks = sections.flatMap { $0 }
        resequence()
        expandedBlockIndex = nil
    }

    /// Two pauses can never follow each other; the first one is kept.
    private func removeStackedPauses() {
        var result: [WorkoutTemplateBlock] = []
        for block in blocks {
            if let previous = result.last, block.groupID == nil, previous.groupID == nil,
               block.isRestOrActiveRecovery, previous.isRestOrActiveRecovery,
               block.resolvedPhase == previous.resolvedPhase {
                continue
            }
            result.append(block)
        }
        if result.count != blocks.count {
            blocks = result
            expandedBlockIndex = nil
            stackedPauseNotice = UUID()
        }
    }

    private func resequence() {
        removeStackedPauses()
        blocks = blocks.enumerated().map { index, block in
            ATHLTHWorkoutPhasePlacement.renumbered(block, sequence: index + 1)
        }
    }

    /// The compact environment picker in Workout Details is authoritative
    /// for the run blocks in both Basic and Advanced. Preserve explicit
    /// treadmill inclines instead of resetting every selection to 0%.
    private func preparedEnvironmentBlock(_ block: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        if block.kind == .run, let id = block.routeID,
           let route = session.savedRoutes.first(where: { $0.id == id || $0.sharedSourceRouteID == id })
            ?? session.workoutRoute(id) {
            return ATHLTHPlannedRoutePreviewPolicy.lockingRoute(block, id: route.id, distanceMeters: route.distanceKilometers * 1_000)
        }
        return ATHLTHPlannedWorkoutMetrics.editorEnvironmentBlock(
            block, environment: studioBasicRunEnvironment,
            shared: usesDirectTrainTogetherSetup,
            inheritsCardioDefault: initialActivity == .running || initialActivity == .walking
        )
    }

    /// The athlete changed the environment for the whole workout. Steps with
    /// their own chosen environment, routes and treadmills keep theirs.
    private func chooseWorkoutEnvironment(_ value: RunEnvironment) {
        environmentChosenManually = true
        studioBasicRunEnvironment = value
        blocks = ATHLTHPlannedWorkoutMetrics.applyingWorkoutEnvironment(
            value, to: blocks, keeping: manualEnvironmentStepIDs)
        if value != .outdoor && !containsExplicitRoute { selectedRouteID = nil }
        persistWorkoutDraft()
    }

    private func synchronizeRunningEnvironment() {
        guard initialActivity == .running || initialActivity == .walking || usesDirectTrainTogetherSetup else { return }
        // Only fill unassigned environments. Explicit per-step choices survive
        // all later recipe edits, including adding a treadmill to another phase.
        let place = studioBasicRunEnvironment
        for index in blocks.indices where blocks[index].kind == .run ||
            (usesDirectTrainTogetherSetup && blocks[index].kind == .exercise) {
            let updated = preparedEnvironmentBlock(blocks[index])
            if blocks[index] != updated {
                blocks[index] = updated
            }
        }
        if !containsExplicitRoute && place != .outdoor && !blocks.contains(where: { $0.kind == .run && $0.isIndoor != true }) {
            if selectedRouteID != nil { selectedRouteID = nil }
            if studioBasicRunMode == .route { studioBasicRunMode = .free }
        }
    }

    private var basicFreeRunningKind: WorkoutKind {
        if quickStartOpenStrength { return .strength }
        if !studioAdvanced &&
           initialActivity == .running && studioBasicRunMode == .free &&
           blocks.isEmpty {
            return .running
        }
        return resolvedWorkoutKind
    }

    private func workoutSnapshot(id: UUID? = nil) -> PlannedSession {
        let requestedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestedBasicTitle: String = {
            guard !studioAdvanced,
                  initialActivity == .running else { return categoryTitle }
            switch studioBasicRunMode {
            case .free: return RunQuickStartMode.free.title
            case .route:
                return session.workoutRoute(selectedRouteID)?.title
                    ?? RunQuickStartMode.route.title
            case .structured:
                return blocks.first?.title ?? RunQuickStartMode.structured.title
            }
        }()
        let suggestedAdvancedTitle = ATHLTHWorkoutNameSuggestion.suggested(
            activity: initialActivity,
            blocks: blocks,
            durationMinutes: resolvedDurationMinutes,
            routeTitle: activeRoute?.title
        )
        let fallbackTitle = !blocks.isEmpty &&
            !isBasicFreeRunningSelected && activeRouteID == nil
            ? suggestedAdvancedTitle : suggestedBasicTitle
        let cleanTitle = requestedTitle.isEmpty
            ? (quickStartOpenStrength ? tr("Free strength training", "Fri styrketrening") : fallbackTitle)
            : requestedTitle

        var snapshotBlocks: [WorkoutTemplateBlock] =
            !studioAdvanced &&
            initialActivity == .running && studioBasicRunMode == .free &&
            blocks.isEmpty
            ? [ATHLTHPlannedRunStepEditor.inheritingIndoor(studioBasicRunEnvironment != .outdoor, to: ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock())]
            : blocks

        snapshotBlocks = snapshotBlocks.map { preparedEnvironmentBlock($0) }
        if !snapshotBlocks.isEmpty {
            snapshotBlocks[0].intervalGhostConfiguration =
                intervalGhostConfiguration.isEnabled && intervalGhostConfiguration.isValid
                    ? intervalGhostConfiguration : nil
        }

        var workout = PlannedSession(
            id: id ?? collaborationWorkoutID ?? UUID(),
            title: cleanTitle,
            kind: basicFreeRunningKind,
            scheduledStart: nil,
            durationMinutes: resolvedDurationMinutes,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: ATHLTHTripWarmup.navigationRouteID(
                blocks: snapshotBlocks,
                selectedRouteID: selectedRouteID,
                workoutKind: basicFreeRunningKind
            ),
            exercises: [],
            notes: nil
        )
        workout.workoutBlocks = snapshotBlocks
        if quickStartOpenStrength {
            workout.workoutBlocks = nil
            workout.notes = "Open strength session · exercises can be added during training"
        }
        if usesDirectTrainTogetherSetup {
            workout.trainTogetherIndoor = ATHLTHPlannedWorkoutMetrics.sharedIndoorFlag(
                for: snapshotBlocks, defaultIndoor: studioBasicRunEnvironment != .outdoor)
            if workout.trainTogetherIndoor == true { workout.routeID = nil }
        }
        if gearSelectionTouched {
            workout.gearIDs = Array(selectedWorkoutGearIDs)
        }
        workout.spotifyPlaylist = selectedSpotifyPlaylist
        workout.spotifyAutoplayOnStart = spotifyAutoplayOnStart
        workout.spotifyIntervalTrack = spotifyIntervalTrack
        workout.audioCoachConfiguration = currentAudioCoachConfiguration
        workout.routeAlertConfiguration = hasOutdoorCardio && routeIsCustomized &&
            activeRoute != nil ? routeGuardianDraft.configuration : nil
        workout.ghostTargetDurationSeconds = hasOutdoorCardio &&
            activeRoute != nil && (quickStartFooter == nil || ghostDraft.enabled)
            ? ghostDraft.targetDuration : nil
        workout.ghostUpdates = workout.ghostTargetDurationSeconds != nil
            ? ghostDraft.resolvedUpdates(
                fallback: settings.ghostRaceAudioConfiguration
              )
            : nil
        if initialActivity == .running,
           category == "running" || category == "treadmill" || (blocks.isEmpty && !studioAdvanced) {
            let cardio = snapshotBlocks.filter { $0.kind == .run }
            if cardio.isEmpty || cardio.contains(where: { $0.isIndoor != true }) {
                workout.workoutCategory = "running"
            } else {
                workout.workoutCategory = cardio.allSatisfy { $0.treadmillInclinePercent != nil } ? "treadmill" : "indoor"
            }
        } else {
            workout.workoutCategory = quickStartOpenStrength ? "strength" : category
        }
        if showsTrainingPlace, let overviewTrainingPlace {
            workout.plannedTrainingPlace = ATHLTHTrainingPlaceMapping.place(from: overviewTrainingPlace)
        }
        workout.includeMotion = motionIncluded ?? ATHLTHMotionWorkoutDefault.accountDefault(owner: session.profile.userID)
        return workout
    }

    // Execution presentation depends on recipe complexity, not editor visibility.
    private var requiresDetailedExecution: Bool {
        ATHLTHWorkoutOverviewPresentationPolicy.requiresDetailedExecution(blocks)
    }

    private func prepareQuickStartSnapshot() -> PlannedSession? {
        actionNotice = nil
        guard canSave, let workout = libraryBoundSnapshot() else { return nil }
        if let issue = onValidateSave?(workout) {
            actionNotice = issue
            return nil
        }
        persistWorkoutDraft()
        return workout
    }

    private func saveWorkout(afterPlanSave: (() -> Void)? = nil) {
        actionNotice = nil
        let invitation = onInvitePlannedFriend != nil && inlineFriendPlan.hasFriends
            ? inlineFriendPlan : nil
        guard canSave, let workout = libraryBoundSnapshot(id: requiredInitialFriendID != nil ? collaborationWorkoutID : invitation?.id) else { return }
        if let issue = onValidateSave?(workout) {
            actionNotice = issue
            return
        }
        if let invitation, let invite = onInvitePlannedFriend {
            guard !collaborationInviteSending else { return }
            collaborationInviteSending = true
            persistWorkoutDraft()
            Task { @MainActor in
                let error = await invite(workout, invitation)
                collaborationInviteSending = false
                if let error {
                    actionNotice = error
                    return
                }
                draftFinished = true
                pendingDraftCheckpoint?.cancel()
                pendingDraftCheckpoint = nil
                UserDefaults.standard.removeObject(forKey: draftStorageKey)
                closeWorkoutEditor()
            }
            return
        }
        if let finalize = onFinalizeSharedWorkout ?? onSaveSharedRevision {
            guard !collaborationInviteSending else { return }
            collaborationInviteSending = true
            Task { @MainActor in
                let error = await finalize(workout)
                collaborationInviteSending = false
                if let error {
                    actionNotice = error
                    return
                }
                draftFinished = true
                pendingDraftCheckpoint?.cancel()
                pendingDraftCheckpoint = nil
                UserDefaults.standard.removeObject(forKey: draftStorageKey)
                closeWorkoutEditor()
            }
            return
        }
        let cleanTitle = workout.title
        // Calendar scheduling expects a duration, but a Basic Free Run
        // itself has NO time/distance target. The estimated calendar slot
        // must not be injected into its open-ended running step.
        let planningMinutes = ATHLTHBasicFreeRunPolicy.scheduledMinutes(
            blocks: workout.workoutBlocks ?? blocks,
            requestedMinutes: resolvedDurationMinutes ?? (containsOpenCardio ? 30 : nil),
            basicFreeRunning: !studioAdvanced &&
                initialActivity == .running && studioBasicRunMode == .free
        )
        if onSaveToPlan == nil, onAddStandalone == nil,
           session.isPublishedWorkoutName(cleanTitle) {
            actionNotice = tr(
                "Choose a different name for a new workout.",
                "Velg et annet navn for en ny treningsøkt."
            )
            return
        }
        if sourceTemplateID != nil, onSaveToPlan == nil, onAddStandalone == nil {
            // Copying an ATHLTH/public recipe is an explicit new workout,
            // never a silent duplicate of the original.
            if ATHLTHWorkoutSearch.normalized(cleanTitle) ==
                ATHLTHWorkoutSearch.normalized(initialSourceTitle) {
                actionNotice = tr(
                    "Give your copy a different name from the original.",
                    "Gi kopien et annet navn enn originaløkten."
                )
                return
            }
            let recipeChanged = blocks != initialCopyBlocks ||
                activeRouteID != initialCopyRouteID ||
                manualDurationMinutes != initialCopyDurationMinutes
            guard recipeChanged else {
                actionNotice = tr(
                    "Change the workout itself before saving. Renaming alone is not enough.",
                    "Endre selve økten før du lagrer. Det holder ikke å bare endre navnet."
                )
                return
            }
        }
        let extras = ATHLTHWorkoutPlannerExtras(
            gearIDs: workout.gearIDs,
            spotifyPlaylist: workout.spotifyPlaylist,
            spotifyAutoplayOnStart: workout.spotifyAutoplayOnStart,
            spotifyIntervalTrack: workout.spotifyIntervalTrack,
            audioCoachConfiguration: workout.audioCoachConfiguration,
            routeAlertConfiguration: workout.routeAlertConfiguration,
            ghostTargetDurationSeconds: workout.ghostTargetDurationSeconds,
            ghostUpdates: workout.ghostUpdates,
            intervalGhostConfiguration: intervalGhostConfiguration.isEnabled &&
                intervalGhostConfiguration.isValid ? intervalGhostConfiguration : nil
        )
        if let onInviteToBuild, !collaborationInviteSent {
            guard !collaborationInviteSending else { return }
            collaborationInviteSending = true
            Task { @MainActor in
                let error = await onInviteToBuild(workout)
                collaborationInviteSending = false
                if let error {
                    actionNotice = error
                    return
                }
                guard onAddStandalone?(workout) == true else {
                    actionNotice = tr("Cannot finish saving this workout",
                                      "Kunne ikke fullføre lagringen av økten")
                    return
                }
                draftFinished = true
                UserDefaults.standard.removeObject(forKey: draftStorageKey)
                closeWorkoutEditor()
            }
            return
        }
        if let onAddStandalone {
            guard onAddStandalone(workout) else {
                actionNotice = tr("Cannot add this workout yet",
                                  "Kunne ikke legge til økten ennå")
                return
            }
        } else if let onSaveToPlan {
            guard onSaveToPlan(
                cleanTitle, workout.workoutBlocks ?? blocks,
                hasOutdoorCardio ? activeRouteID : nil,
                planningMinutes, manualDurationMinutes != nil, extras
            ) else {
                actionNotice = tr("Cannot save this workout yet",
                                  "Kunne ikke lagre økten ennå")
                return
            }
            if !pendingCopyDayIDs.isEmpty, let onCopyToPlan {
                guard onCopyToPlan(
                    cleanTitle, workout.workoutBlocks ?? blocks,
                hasOutdoorCardio ? activeRouteID : nil,
                    planningMinutes, Array(pendingCopyDayIDs).sorted(), extras
                ) else {
                    actionNotice = tr("Workout saved; check copy destinations",
                                      "Økten er lagret. Kontroller kopieringsdagene.")
                    return
                }
            }
        } else if let onSaveToLibrary {
            onSaveToLibrary(workout)
        } else {
            if let sourceTemplateID {
                var personalized = workout
                personalized.workoutTemplateID = sourceTemplateID
                session.saveSharedWorkout(
                    personalized, sourceSessionID: sourceTemplateID
                )
            } else {
                session.saveSharedWorkout(workout)
            }
        }
        // Main sections are indexed when their session/template is committed
        // by AppSessionStore, not through a special button in this editor.
        draftFinished = true
        pendingDraftCheckpoint?.cancel()
        pendingDraftCheckpoint = nil
        UserDefaults.standard.removeObject(forKey: draftStorageKey)
        if let afterPlanSave, onSaveToPlan != nil {
            afterPlanSave()
        } else {
            closeWorkoutEditor()
        }
    }

    private var resolvedWorkoutKind: WorkoutKind { activityProfile.workoutKind }

    // Presentation preference only; the workout model always stores seconds.
    private func durationEntryEditor(_ index: Int) -> some View {
        ATHLTHPlannedDurationEditor(durationSeconds: $blocks[index].durationSeconds)
    }

}

struct SavedWorkoutPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore

    let onSelect: (PlannedSession) -> Void

    var body: some View {
        NavigationStack {
            List {
                if session.personalWorkoutTemplates.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(english: "No saved workouts", norwegian: "Ingen lagrede økter"),
                        systemImage: "rectangle.stack",
                        description: Text(
                            ATHLTHLocalization.choose(english: "Save or create a workout in Library first.", norwegian: "Lagre eller opprett en økt i Bibliotek først.")
                        )
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(
                        session.personalWorkoutTemplates
                    ) { workout in
                        Button {
                            onSelect(workout)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(
                                    systemName:
                                        workout.isStructuredWorkout
                                            ? "rectangle.stack.fill"
                                            : workout.kind.systemImage
                                )
                                .foregroundStyle(
                                    ATHLTHTheme.accent
                                )
                                .frame(width: 34, height: 34)
                                .background(
                                    ATHLTHTheme.accentSoft,
                                    in: RoundedRectangle(
                                        cornerRadius: 10,
                                        style: .continuous
                                    )
                                )

                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    Text(workout.title)
                                        .font(
                                            .subheadline
                                                .weight(.semibold)
                                        )
                                        .foregroundStyle(
                                            ATHLTHTheme.primaryText
                                        )

                                    Text(
                                        workout.isStructuredWorkout
                                            ? "\(workout.resolvedWorkoutBlocks.count) blocks · \(workout.workoutCategory?.capitalized ?? "Workout")"
                                            : workout.kind.title
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(
                                    systemName: "chevron.right"
                                )
                                .font(.caption.bold())
                                .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "My Workouts", norwegian: "Mine økter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}


/// Workout-specific virtual Ghost settings. This does not change global Ghost
/// preferences and keeps the simple on/off + pace flow above advanced options.
private struct ATHLTHIntervalGhostSettingsView: View {
    @Binding var configuration: ATHLTHIntervalGhostPacer.WorkoutConfiguration
    @Binding var blocks: [WorkoutTemplateBlock]
    @State private var showAdvanced = false

    private var paceText: Binding<String> {
        Binding(
            get: {
                let value = Int(configuration.defaultPaceSecondsPerKilometer)
                return String(format: "%d:%02d", value / 60, value % 60)
            },
            set: {
                if let pace = ATHLTHGhostPaceTimeConversion.paceSeconds(from: $0) {
                    configuration.defaultPaceSecondsPerKilometer = pace
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Virtuell Ghost for intervaller", isOn: $configuration.isEnabled)
                .font(.headline)
            if configuration.isEnabled {
                HStack {
                    Text("Måltempo")
                    Spacer()
                    TextField("5:00", text: paceText)
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                    Text("min/km")
                        .font(.caption)
                }
                Picker("Gjelder", selection: $configuration.coverage) {
                    Text("Hele økten").tag(
                        ATHLTHIntervalGhostPacer.WorkoutConfiguration.Coverage.entireWorkout)
                    Text("Kun hoveddel").tag(
                        ATHLTHIntervalGhostPacer.WorkoutConfiguration.Coverage.mainOnly)
                    Text("Valgte deler").tag(
                        ATHLTHIntervalGhostPacer.WorkoutConfiguration.Coverage.selectedSegments)
                }
                .pickerStyle(.menu)

                DisclosureGroup("Avanserte Ghost-innstillinger", isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Aktiv pause", selection: $configuration.pauseBehavior) {
                            Text("Stopp Ghost").tag(
                                ATHLTHIntervalGhostPacer.WorkoutConfiguration.PauseBehavior.freeze)
                            Text("Følg min distanse").tag(
                                ATHLTHIntervalGhostPacer.WorkoutConfiguration.PauseBehavior.followActualDistance)
                            Text("Eget tempo").tag(
                                ATHLTHIntervalGhostPacer.WorkoutConfiguration.PauseBehavior.customPace)
                        }
                        .onChange(of: configuration.pauseBehavior) { _, value in
                            if value == .customPace &&
                                configuration.recoveryPaceSecondsPerKilometer == nil {
                                configuration.recoveryPaceSecondsPerKilometer = 420
                            }
                        }
                        if configuration.pauseBehavior == .customPace {
                            Stepper(
                                ATHLTHLocalization.choose(english: "Recovery pace: ", norwegian: "Pausetempo: ") + "\(Int(configuration.recoveryPaceSecondsPerKilometer ?? 420) / 60):\(String(format: "%02d", Int(configuration.recoveryPaceSecondsPerKilometer ?? 420) % 60)) min/km",
                                value: Binding(
                                    get: { Int(configuration.recoveryPaceSecondsPerKilometer ?? 420) },
                                    set: { configuration.recoveryPaceSecondsPerKilometer = Double($0) }
                                ),
                                in: 120...1800,
                                step: 15
                            )
                        }
                        if configuration.coverage == .selectedSegments {
                            ForEach(blocks, id: \.editorDragID) { block in
                                Toggle(block.title, isOn: Binding(
                                    get: {
                                        configuration.segments.first {
                                            $0.id == (block.ghostSegmentID ?? block.editorDragID)
                                        }?.enabled ?? false
                                    },
                                    set: { enabled in
                                        if let index = blocks.firstIndex(where: {
                                            $0.editorDragID == block.editorDragID
                                        }), blocks[index].ghostSegmentID == nil {
                                            blocks[index].ghostSegmentID = UUID()
                                        }
                                        let stableID = blocks.first(where: {
                                            $0.editorDragID == block.editorDragID
                                        })?.ghostSegmentID ?? block.editorDragID
                                        let priorPace = configuration.segments.first {
                                            $0.id == stableID
                                        }?.paceSecondsPerKilometer
                                        configuration.segments.removeAll {
                                            $0.id == stableID
                                        }
                                        configuration.segments.append(.init(
                                            id: stableID,
                                            enabled: enabled,
                                            paceSecondsPerKilometer: priorPace
                                        ))
                                    }
                                ))
                                if let stableID = block.ghostSegmentID,
                                   configuration.segments.contains(where: {
                                       $0.id == stableID && $0.enabled
                                   }) {
                                    Stepper(
                                        ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo") + " \(Int(configuration.segments.first(where: { $0.id == stableID })?.paceSecondsPerKilometer ?? configuration.defaultPaceSecondsPerKilometer) / 60) min/km",
                                        value: Binding(
                                            get: { Int(configuration.segments.first(where: { $0.id == stableID })?.paceSecondsPerKilometer ?? configuration.defaultPaceSecondsPerKilometer) },
                                            set: { newPace in
                                                guard let index = configuration.segments.firstIndex(where: { $0.id == stableID }) else { return }
                                                configuration.segments[index].paceSecondsPerKilometer = Double(newPace)
                                            }
                                        ), in: 120...1800, step: 5
                                    )
                                    .font(.caption)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .padding(15)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
        .tint(ATHLTHPlanDesign.accentInk)
    }
}


// Geometry-only rules: the workbench does not own a workout or capture session.
enum ATHLTHWorkoutStudioLayoutPolicy {
    static func panelCount(isIPad: Bool, planned: Bool, advanced: Bool, width: CGFloat, accessibility: Bool, inspectorRequested: Bool = false) -> Int {
        guard isIPad, planned, width.isFinite, !accessibility else { return 1 }
        if advanced { return width >= 1000 ? 3 : 1 }
        if inspectorRequested && width >= 1000 { return 3 }
        return width >= 720 ? 2 : 1
    }

    static func widths(total: CGFloat, summaryFraction: Double, inspectorFraction: Double, advanced: Bool) -> (summary: CGFloat, inspector: CGFloat) {
        let width = max(0, total - (advanced ? 52 : 26))
        let maximumSummary = advanced ? min(390, max(255, width - 290 - 310)) : min(390, max(280, width - 320))
        let summary = min(maximumSummary, max(advanced ? 255 : 280, width * CGFloat(min(0.39, max(0.23, summaryFraction)))))
        let inspector = advanced ? min(440, max(290, min(width - summary - 310, width * CGFloat(min(0.39, max(0.23, inspectorFraction)))))) : 0
        return (summary, inspector)
    }
}


/// Bounded, editor-local recipe history. It never writes to a live session,
/// and a route change deliberately starts a new history segment.
struct ATHLTHWorkoutWorkbenchHistory {
    struct Recipe: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let phases: Set<WorkoutPhaseKind>
        let routeID: UUID?
        var ownedBlockIDs: Set<UUID> = []
        var runMode: RunQuickStartMode? = nil

        static func == (lhs: Recipe, rhs: Recipe) -> Bool {
            lhs.blocks == rhs.blocks &&
                lhs.blocks.map(\.editorDragID) == rhs.blocks.map(\.editorDragID) &&
                lhs.phases == rhs.phases && lhs.routeID == rhs.routeID &&
                lhs.ownedBlockIDs == rhs.ownedBlockIDs && lhs.runMode == rhs.runMode
        }
    }

    private var current: Recipe?
    private var previous: [Recipe] = []
    private var next: [Recipe] = []
    var canUndo: Bool { !previous.isEmpty }
    var canRedo: Bool { !next.isEmpty }
    var hasAvailableAction: Bool { canUndo || canRedo }

    func matchesCurrent(_ recipe: Recipe) -> Bool { current == recipe }

    mutating func reset(to recipe: Recipe) {
        current = recipe
        previous.removeAll()
        next.removeAll()
    }

    mutating func record(_ recipe: Recipe) {
        guard let current else { reset(to: recipe); return }
        guard current != recipe else { return }
        guard current.routeID == recipe.routeID else { reset(to: recipe); return }
        previous.append(current)
        if previous.count > 30 { previous.removeFirst() }
        self.current = recipe
        next.removeAll()
    }

    mutating func undo() -> Recipe? {
        guard let current, let target = previous.popLast() else { return nil }
        next.append(current)
        self.current = target
        return target
    }

    mutating func redo() -> Recipe? {
        guard let current, let target = next.popLast() else { return nil }
        previous.append(current)
        self.current = target
        return target
    }
}


/// Lightweight library reference. Full instructions are only built when expanded.
private struct ATHLTHStudioExerciseInfoRow: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let entry: ExerciseLibraryEntry
    var showsExerciseIdentity = true
    var fallbackDescription: String? = nil
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    if showsExerciseIdentity {
                        ExerciseArtwork(entry: entry, size: 48).equatable()
                        VStack(alignment: .leading, spacing: 3) {
                            Text(library.localizedExerciseName(entry)).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink).lineLimit(1)
                            Text(ATHLTHLocalization.choose(english: "Exercise information", norwegian: "Om øvelsen · Slik gjør du")).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    } else {
                        Label(ATHLTHLocalization.choose(english: "How to perform the exercise", norwegian: "Slik gjør du øvelsen"), systemImage: "info.circle")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
                }.frame(minHeight: showsExerciseIdentity ? 48 : 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(expanded ? ATHLTHLocalization.choose(english: "Expanded", norwegian: "Åpen") : ATHLTHLocalization.choose(english: "Collapsed", norwegian: "Lukket"))
            if expanded {
                // What the exercise is comes first, then how it is done.
                let summary = library.localizedExerciseSummary(entry) ?? ""
                if let description = summary.isEmpty ? fallbackDescription : summary, !description.isEmpty {
                    Text(description).font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let instructions = library.localizedExerciseInstructions(entry)
                if !instructions.isEmpty {
                    ATHLTHExercisePhaseStrip(entry: entry)
                    if showsExerciseIdentity {
                        Text(ATHLTHLocalization.choose(english: "How to perform", norwegian: "Slik utføres øvelsen")).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                    ForEach(Array(instructions.enumerated()), id: \.offset) { index, instruction in
                        HStack(alignment: .top, spacing: 6) {
                            Text("\(index + 1).").monospacedDigit().foregroundStyle(ATHLTHTrainDesign.bronze)
                            Text(instruction).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }.font(.caption)
                    }
                }
                let tips = library.localizedExerciseTips(entry)
                if !tips.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "Technique tips", norwegian: "Teknikktips"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
                        Label(tip, systemImage: "checkmark")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, showsExerciseIdentity ? 10 : 12)
        .padding(.top, showsExerciseIdentity ? 10 : 0)
        .padding(.bottom, showsExerciseIdentity ? 10 : (expanded ? 12 : 0))
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.5), in: RoundedRectangle(cornerRadius: showsExerciseIdentity ? 14 : 12))
        .accessibilityIdentifier("athlth-studio-exercise-library-information")
    }
}


private struct ATHLTHStudioQuickStepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkoutTemplateBlock
    let onSave: (WorkoutTemplateBlock) -> Void
    init(original: WorkoutTemplateBlock, onSave: @escaping (WorkoutTemplateBlock) -> Void) {
        _draft = State(initialValue: original); self.onSave = onSave
    }
    var body: some View {
        NavigationStack {
            Form {
                if draft.kind == .run || draft.kind == .exercise {
                    if draft.routeID != nil || ATHLTHRunningLibraryExerciseAdapter.isTreadmill(draft) || ATHLTHRunningLibraryExerciseAdapter.isHill(draft) {
                        LabeledContent(ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø"),
                            value: draft.routeID != nil || ATHLTHRunningLibraryExerciseAdapter.isHill(draft) ? ATHLTHLocalization.choose(english: "Outdoor", norwegian: "Ute") :
                                ATHLTHLocalization.choose(english: "Indoor", norwegian: "Inne"))
                    } else {
                        Picker(ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø"), selection: Binding(
                            get: { draft.isIndoor == true },
                            set: { draft = ATHLTHPlannedRunStepEditor.applyingIndoor($0, to: draft) })) {
                                Text(ATHLTHLocalization.choose(english: "Outdoor", norwegian: "Ute")).tag(false)
                                Text(ATHLTHLocalization.choose(english: "Indoor", norwegian: "Inne")).tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                if draft.kind == .run {
                    if draft.routeID != nil {
                        LabeledContent(ATHLTHLocalization.choose(english: "Full route", norwegian: "Hele ruten"), value: ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(draft.distanceMeters ?? 0))
                    } else if draft.assessmentMethod == nil {
                        Picker("Delmål", selection: Binding(get: { ATHLTHPlannedRunStepEditor.endGoal(for: draft) }, set: { draft = ATHLTHPlannedRunStepEditor.applying($0, to: draft) })) {
                            Text(ATHLTHLocalization.choose(english: "Free", norwegian: "Fri")).tag(ATHLTHPlannedRunStepEditor.EndGoal.open)
                            Text("Tid").tag(ATHLTHPlannedRunStepEditor.EndGoal.time)
                            Text("Distanse").tag(ATHLTHPlannedRunStepEditor.EndGoal.distance)
                        }.pickerStyle(.segmented)
                        if draft.durationSeconds != nil { ATHLTHPlannedDurationEditor(durationSeconds: $draft.durationSeconds) }
                        if draft.distanceMeters != nil {
                            Stepper(ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(draft.distanceMeters ?? 1000), value: Binding(get: { draft.distanceMeters ?? 1000 }, set: { draft.distanceMeters = $0 }), in: 100...100_000, step: 100)
                        }
                    }
                    Picker("Pulssone", selection: Binding(get: { draft.targetHeartRateZone ?? 0 }, set: { draft.targetHeartRateZone = $0 == 0 ? nil : $0 })) {
                        Text("Ingen").tag(0)
                        ForEach(1...5, id: \.self) { Text(ATHLTHLocalization.choose(english: "Zone \($0)", norwegian: "Sone \($0)")).tag($0) }
                    }
                    if ATHLTHRunningLibraryExerciseAdapter.supportsIncline(draft) {
                        Stepper(value: Binding(get: { draft.treadmillInclinePercent ?? 0 }, set: { draft.treadmillInclinePercent = $0; draft.isIndoor = true }), in: 0...20, step: 0.5) {
                            Text(ATHLTHLocalization.choose(english: "Incline: ", norwegian: "Stigning: ") + (draft.treadmillInclinePercent ?? 0).formatted(.number.precision(.fractionLength(0...1))) + " %")
                        }
                    }
                    if ATHLTHRunningLibraryExerciseAdapter.isStairs(draft) {
                        Stepper(value: Binding(get: { ATHLTHRunningLibraryExerciseAdapter.stairSteps(draft) ?? 0 },
                                              set: { ATHLTHRunningLibraryExerciseAdapter.settingStairSteps($0, on: &draft) }), in: 0...5_000, step: 10) {
                            Text(ATHLTHLocalization.choose(english: "Stairs: ", norwegian: "Trapper: ") + (ATHLTHRunningLibraryExerciseAdapter.stairText(draft) ?? ATHLTHLocalization.choose(english: "not set", norwegian: "ikke satt")))
                        }
                    }
                    if ATHLTHRunningLibraryExerciseAdapter.isHill(draft) {
                        Stepper(value: Binding(get: { draft.targetGradientPercent ?? 5 }, set: { draft.targetGradientPercent = $0 }), in: 1...30, step: 1) {
                            Text(ATHLTHLocalization.choose(english: "Incline: ", norwegian: "Stigning: ") + (draft.targetGradientPercent ?? 5).formatted(.number.precision(.fractionLength(0...1))) + " %")
                        }
                    }
                    if draft.targetPaceMaxSecondsPerKilometer == nil {
                        Toggle("Måltempo", isOn: Binding(get: { draft.targetPaceSecondsPerKilometer != nil }, set: { draft.targetPaceSecondsPerKilometer = $0 ? 360 : nil }))
                        if let pace = draft.targetPaceSecondsPerKilometer {
                            Stepper(String(format: "%d:%02d min/km", Int(pace) / 60, Int(pace) % 60), value: Binding(get: { draft.targetPaceSecondsPerKilometer ?? 360 }, set: { draft.targetPaceSecondsPerKilometer = $0 }), in: 120...1800, step: 5)
                        }
                    }
                } else if draft.kind == .exercise {
                    if draft.individualSetTargets?.isEmpty != false && draft.compoundExerciseID == nil && draft.sourceLoadAlternativesKilograms?.isEmpty != false {
                        Stepper(ATHLTHLocalization.choose(english: "\(draft.setCount ?? 1) sets", norwegian: "\(draft.setCount ?? 1) sett"), value: Binding(get: { draft.setCount ?? 1 }, set: { draft.setCount = $0 }), in: 1...20)
                        if draft.durationSeconds != nil { ATHLTHPlannedDurationEditor(durationSeconds: $draft.durationSeconds) }
                        else if draft.targetRepetitionsMaximum == nil {
                            Stepper("\(draft.repetitions ?? 10) reps", value: Binding(get: { draft.repetitions ?? 10 }, set: { draft.repetitions = $0 }), in: 1...100)
                        }
                        Toggle("Vektmål", isOn: Binding(get: { draft.targetWeightKilograms != nil }, set: { draft.targetWeightKilograms = $0 ? 0 : nil }))
                        if let weight = draft.targetWeightKilograms {
                            Stepper(weight.formatted(.number.precision(.fractionLength(0...1))) + " kg", value: Binding(get: { draft.targetWeightKilograms ?? 0 }, set: { draft.targetWeightKilograms = $0 }), in: 0...500, step: 0.5)
                        }
                    } else { Text("Individuelle sett og sammensatte øvelser redigeres i full detaljvisning.") }
                }
            }.navigationTitle("Hurtigjustering").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Ferdig") { onSave(draft); dismiss() } }
                }
        }
    }
}


/// Review existing recipes locally. Never replace grouped intervals, tests,
/// route distance, individualized sets or user-authored load ranges implicitly.
struct StudioTimeBudget {
    let source: [WorkoutTemplateBlock]
    let timeLimit: Int
    let keepWarmup: Bool
    let keepCooldown: Bool
    let keepSets: Bool

    static func ordinaryStrength(_ step: WorkoutTemplateBlock) -> Bool {
        step.kind == .exercise && step.groupID == nil && step.groupKind == nil &&
        step.executionGroupID == nil && step.executionRound == nil && step.assessmentMethod == nil &&
        step.compoundExerciseID == nil && step.individualSetTargets?.isEmpty != false &&
        step.sourceLoadAlternativesKilograms?.isEmpty != false &&
        (step.repetitions ?? 0) > 0 && step.durationSeconds == nil
    }
}

/// One read-only historical reference projection for overview and Coach.
private enum ATHLTHWorkoutPersonalReferences {
    struct Result {
        let cardio: [String]
        let strength: [String]
    }

    static func make(blocks: [WorkoutTemplateBlock], workouts: [WorkoutSummary],
                     strengthHistory: [StrengthWorkoutLog], entries: [ExerciseLibraryEntry], includeAllPhases: Bool = false) -> Result {
        let runs = workouts.filter { $0.activity == .running }
            .map { ATHLTHCoachRunningIntelligence.Exposure($0) }
        let walks = workouts.filter { $0.activity == .walking }
            .map { ATHLTHCoachRunningIntelligence.Exposure($0) }
        var cardioLines: [String] = []
        var strengthLines: [String] = []
        for block in blocks where includeAllPhases || block.resolvedPhase == .main {
            if cardioLines.count < 4,
               let estimate = ATHLTHCoachRunningIntelligence.steadyPreview(
                for: block, history: block.cardioActivity == .walking ? walks : runs
               ) {
                let pace = Int(estimate.paceSecondsPerKilometer.rounded())
                let paceText = String(format: "%d:%02d", pace / 60, pace % 60)
                let km = String(format: "%.2f", estimate.distanceMeters / 1_000)
                cardioLines.append(block.title + ": " + paceText + " min/km · " +
                    ATHLTHWorkoutDurationEstimator.conciseDuration(estimate.durationSeconds) +
                    " · " + km + " km (" + String(estimate.comparableSessions) + ATHLTHLocalization.choose(english: " workouts)", norwegian: " økter)"))
            }
            if strengthLines.count < 4, StudioTimeBudget.ordinaryStrength(block),
               block.targetWeightKilograms == nil, block.individualSetTargets?.isEmpty != false,
               let reps = block.repetitions,
               let snapshot = block.exerciseSnapshot ??
                ATHLTHExerciseReferenceResolver.resolve(block, in: entries)?.exercise.snapshot,
               let evidence = ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(
                for: snapshot, history: strengthHistory,
                sets: block.setCount ?? 1, reps: reps, allowAdditionalRep: false
               ) {
                strengthLines.append(block.title + ": " +
                    String(format: "%g", evidence.weightKg) + ATHLTHLocalization.choose(english: " kg at ", norwegian: " kg ved ") + String(reps) + " reps")
            }
        }
        return Result(cardio: cardioLines, strength: strengthLines)
    }
}

/// The health/strength observers exist only when the athlete opens this
/// optional section. Normal overview scrolling never reads history.
private struct ATHLTHWorkoutPersonalReferenceCard: View {
    @EnvironmentObject private var session: AppSessionStore
    let blocks: [WorkoutTemplateBlock]
    var stepDetails = false
    var route: TrainingRoute? = nil
    @State private var expanded = false

    var body: some View {
        if session.signedIn && CoachHistoryPermission.isEnabled(userID: session.profile.userID) {
            DisclosureGroup(isExpanded: $expanded) {
                if expanded {
                    ATHLTHWorkoutPersonalReferenceContent(blocks: blocks, stepDetails: stepDetails, route: route)
                        .id(session.profile.userID)
                }
            } label: {
                Label(stepDetails ? ATHLTHLocalization.choose(english: "Personal estimates and last workout", norwegian: "Personlig estimat og sist utført") : ATHLTHLocalization.choose(english: "Personal estimates", norwegian: "Personlige estimater"),
                      systemImage: "chart.line.uptrend.xyaxis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .tint(ATHLTHPlanDesign.accentInk)
            .padding(.horizontal, 12)
            .athlthPlanCard(radius: 16)
            .accessibilityIdentifier("athlth-workout-personal-estimates")
            .onChange(of: session.profile.userID) { _, _ in expanded = false }
            .onChange(of: session.signedIn) { _, _ in expanded = false }
        }
    }
}

private struct ATHLTHWorkoutPersonalReferenceContent: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var strengthHistory: StrengthWorkoutStore
    @EnvironmentObject private var phoneHistory: IPhoneWorkoutStore
    let blocks: [WorkoutTemplateBlock]
    var stepDetails = false
    var route: TrainingRoute? = nil

    var body: some View {
        ATHLTHCoachWorkoutEvidenceReader { workouts in
            referenceContent(workouts)
        }
    }

    @ViewBuilder
    private func referenceContent(_ workouts: [WorkoutSummary]) -> some View {
            if session.signedIn && CoachHistoryPermission.isEnabled(userID: session.profile.userID) {
                let refs = ATHLTHWorkoutPersonalReferences.make(
                    blocks: blocks, workouts: workouts,
                    strengthHistory: strengthHistory.recordingAccountID == session.profile.userID ? strengthHistory.workoutHistory : [],
                    entries: exerciseLibrary.selectableExercises, includeAllPhases: stepDetails)
                let last = stepDetails ? lastPerformance() : nil
                VStack(alignment: .leading, spacing: 9) {
                    if let last {
                        Label(last, systemImage: "clock.arrow.circlepath")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if refs.cardio.isEmpty && refs.strength.isEmpty && last == nil {
                        Text(ATHLTHLocalization.choose(english: "Not enough comparable workouts for a personal estimate.", norwegian: "Ikke nok sammenlignbare økter til et personlig estimat."))
                    } else if !refs.cardio.isEmpty || !refs.strength.isEmpty {
                        ForEach(Array((refs.cardio + refs.strength).enumerated()), id: \.offset) { _, line in
                            Text(line).foregroundStyle(ATHLTHPlanDesign.ink)
                        }
                        Text(ATHLTHLocalization.choose(english: "Based on history, not a workout target. Your selected goals remain unchanged.", norwegian: "Basert på historikk, ikke et treningsmål. Dine valgte mål beholdes."))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
            }
    }

    private func lastPerformance() -> String? {
        guard let block = blocks.first else { return nil }
        let prefix = ATHLTHLocalization.choose(english: "Last completed", norwegian: "Sist utført")
        if let route {
            guard phoneHistory.recordingAccountID == session.profile.userID else { return nil }
            let ids = Set([route.id, route.sharedSourceRouteID].compactMap { $0 })
            let match = phoneHistory.history.filter { workout in
                guard let end = workout.end, end <= Date(), workout.start <= end,
                      workout.walking == (block.cardioActivity == .walking),
                      let id = workout.plannedComparisonRouteID ?? workout.plannedRouteID,
                      ids.contains(id),
                      workout.finalLeaderboardEligible == true,
                      (workout.structuredRunningWorkout?.steps.count ?? 1) == 1 else { return false }
                let elapsed = workout.elapsed(at: end)
                return elapsed.isFinite && elapsed > 0
            }.max { ($0.end ?? $0.start) < ($1.end ?? $1.start) }
            guard let match, let end = match.end else { return nil }
            return prefix + " · " + end.formatted(.dateTime.day().month().year()) + " · " +
                ATHLTHWorkoutDurationEstimator.conciseDuration(match.elapsed(at: end))
        }
        if block.kind == .run, block.routeID == nil {
            guard phoneHistory.recordingAccountID == session.profile.userID else { return nil }
            let walking = block.cardioActivity == .walking
            let expectedEnvironment: RunEnvironment = block.treadmillInclinePercent != nil
                ? .treadmill : (block.isIndoor == true ? .indoor : .outdoor)
            let latest = phoneHistory.history.filter { workout in
                guard let end = workout.end, end <= Date(), workout.start <= end,
                      workout.walking == walking, workout.runEnvironment == expectedEnvironment,
                      workout.plannedRouteID == nil,
                      (workout.structuredRunningWorkout?.steps.count ?? 1) == 1,
                      workout.distanceMeters.isFinite, workout.distanceMeters > 0 else { return false }
                let elapsed = workout.elapsed(at: end)
                return elapsed.isFinite && elapsed > 0
            }.max { ($0.end ?? $0.start) < ($1.end ?? $1.start) }
            if let latest, let end = latest.end {
                return ATHLTHLocalization.choose(english: "Last similar workout", norwegian: "Sist lignende økt") + " · " +
                    end.formatted(.dateTime.day().month().year()) + " · " +
                    ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(latest.distanceMeters) + " · " +
                    ATHLTHWorkoutDurationEstimator.conciseDuration(latest.elapsed(at: end))
            }
        }
        if block.kind == .exercise, strengthHistory.recordingAccountID == session.profile.userID,
           let snapshot = block.exerciseSnapshot ??
               ATHLTHExerciseReferenceResolver.resolve(block, in: exerciseLibrary.selectableExercises)?.exercise.snapshot {
            let recent = ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
                strengthHistory.workoutHistory, now: Date(), earliest: .distantPast)
            for workout in recent {
                let matching = workout.exercises.filter {
                    $0.isEmbeddedRunningInterval != true &&
                    ATHLTHCoachStrengthComparableHistory.isSameExercise(snapshot, $0.exercise)
                }
                guard matching.count == 1, let exercise = matching.first else { continue }
                let sets = exercise.sets.filter(\.countsTowardTrainingLoad)
                guard !sets.isEmpty else { continue }
                let values = sets.compactMap { set -> String? in
                    guard let reps = set.resolvedCompletedReps, reps > 0 else { return nil }
                    guard let kg = set.completedWeightKilograms, kg.isFinite, kg >= 0 else { return "\(reps) reps" }
                    return "\(reps) × " + kg.formatted(.number.precision(.fractionLength(0...2))) + " kg"
                }
                let result = values.isEmpty ? "\(sets.count) " + ATHLTHLocalization.choose(english: "sets", norwegian: "sett")
                    : values.prefix(4).joined(separator: " · ") + (values.count > 4 ? " …" : "")
                return prefix + " · " + (workout.endedAt ?? workout.startedAt).formatted(.dateTime.day().month().year()) + " · " + result
            }
        }
        return nil
    }

}

/// Local press feedback; no animation of the recipe or scroll layout.
private struct ATHLTHOverviewActionPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
