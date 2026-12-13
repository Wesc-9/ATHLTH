import SwiftUI

/// A bounded, deterministic action scan that checks invitation-stage and
/// active competitions fairly without querying all historical series.
enum ATHLTHArenaActionSelection {
    static let maxChecked = 12
    private static let guaranteedPerStatus = 6

    static func candidates(
        from all: [ATHLTHArenaRemoteSeries]
    ) -> [ATHLTHArenaRemoteSeries] {
        let eligible = all.filter { $0.status == "draft" || $0.status == "active" }
        func earlier(_ lhs: ATHLTHArenaRemoteSeries, _ rhs: ATHLTHArenaRemoteSeries) -> Bool {
            let l = lhs.endsAt ?? .distantFuture
            let r = rhs.endsAt ?? .distantFuture
            if l != r { return l < r }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        let drafts = eligible.filter { $0.status == "draft" }.sorted(by: earlier)
        let active = eligible.filter { $0.status == "active" }.sorted(by: earlier)
        let guaranteed = Array(drafts.prefix(guaranteedPerStatus)) +
            Array(active.prefix(guaranteedPerStatus))
        let chosenIDs = Set(guaranteed.map(\.id))
        let overflow = eligible.filter { !chosenIDs.contains($0.id) }
            .sorted(by: earlier)
        return Array((guaranteed + overflow).prefix(maxChecked))
    }
}
