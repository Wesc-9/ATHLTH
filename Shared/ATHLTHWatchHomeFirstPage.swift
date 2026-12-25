import Foundation

/// What the first page on Apple Watch shows. The nearest thing to do wins:
/// the plan, then a shared workout, then one sent from iPhone, then today's
/// recommendation. A free run is always available.
enum ATHLTHWatchHomeFirstPage: Equatable {
    case planned(WatchTodayWorkoutTransfer)
    case shared(WatchSharedLobbyReference)
    case sent(WatchPreparedWorkoutTransfer)
    case recommended(WatchPreparedWorkoutTransfer)
    case freeRun

    static func choose(
        planned: [WatchTodayWorkoutTransfer],
        shared: [WatchSharedLobbyReference],
        sent: [WatchPreparedWorkoutTransfer],
        recommended: WatchPreparedWorkoutTransfer?
    ) -> ATHLTHWatchHomeFirstPage {
        if let next = planned.first { return .planned(next) }
        if let next = shared.first { return .shared(next) }
        if let next = sent.first { return .sent(next) }
        if let recommended { return .recommended(recommended) }
        return .freeRun
    }

    /// Nil when the kind of workout is not known.
    var kind: WatchWorkoutKind? {
        switch self {
        case .planned(let workout): workout.kind
        case .shared: nil
        case .sent(let recipe), .recommended(let recipe): recipe.kind
        case .freeRun: .running
        }
    }

    var title: String? {
        switch self {
        case .planned(let workout): workout.title
        case .shared(let reference): reference.title
        case .sent(let recipe), .recommended(let recipe): recipe.title
        case .freeRun: nil
        }
    }
}
