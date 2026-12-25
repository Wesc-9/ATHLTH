import Foundation

/// Transparent, offline-first recommendations for the Home day sheet.
/// No AI claim or medical inference: uses actual available workout recipes
/// and broad recent workout types, never guessed readiness or target loads.
struct ATHLTHInspirationRecentActivity: Hashable {
    let kind: WorkoutKind
    let startedAt: Date
}
