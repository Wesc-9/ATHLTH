import Foundation

/// Keeps the iPad Home plan heading truthful for active, future and missing
/// plans. Cloud presence is displayed separately from local plan timing.
enum ATHLTHStudioHomePlanHeroPolicy {
    static func statusLabel(
        for status: TrainingPlanTimingStatus?,
        norwegian: Bool
    ) -> String {
        switch status {
        case .active:
            return norwegian ? "AKTIV TRENINGSPLAN" : "ACTIVE TRAINING PLAN"
        case .upcoming:
            return norwegian ? "KOMMENDE TRENINGSPLAN" : "UPCOMING TRAINING PLAN"
        case .completed:
            return norwegian ? "FULLFØRT TRENINGSPLAN" : "COMPLETED TRAINING PLAN"
        case .unscheduled:
            return norwegian ? "TRENINGPLAN UTEN DATO" : "UNSCHEDULED TRAINING PLAN"
        case nil:
            return norwegian ? "INGEN AKTIV TRENINGSPLAN" : "NO ACTIVE TRAINING PLAN"
        }
    }
}


/// Use actual available detail width, not physical screen width.
enum ATHLTHStudioHomeRowPolicy {
    static func widths(availableWidth: CGFloat, accessibility: Bool) -> (workout: CGFloat, calendar: CGFloat, readiness: CGFloat)? {
        guard availableWidth.isFinite, availableWidth >= 850, !accessibility else { return nil }
        let content = min(availableWidth, 1500) - 44
        let readiness = min(330, max(240, content * 0.27))
        let calendar = min(340, max(205, content * 0.26))
        let workout = content - readiness - calendar - 36
        guard workout >= 300 else { return nil }
        return (workout, calendar, readiness)
    }
}
