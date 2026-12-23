import SwiftUI
import UIKit

/// Cached 88-point map image with the actual route drawn on top. The plain
/// route line is shown at once and stays when no map can be loaded.
struct ATHLTHWorkoutRouteThumbnail: View {
    @EnvironmentObject private var session: AppSessionStore
    let route: TrainingRoute
    let size: CGFloat
    @State private var identityMemo = RouteMapSnapshotIdentityMemo()
    @State private var image: UIImage?
    @State private var loadedID: String?

    var body: some View {
        let requestID = identityMemo.key(
            route: route, size: CGSize(width: 88, height: 88),
            scale: 2, account: session.profile.userID
        )
        ZStack {
            ATHLTHPlanDesign.selectedSurface
            if loadedID == requestID, let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "map").foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .accessibilityHidden(true)
        .task(id: requestID) {
            guard !Task.isCancelled else { return }
            let mapID = requestID + "|workout-map"
            if let cached = RouteMapSnapshotCache.cachedImage(requestID: mapID) {
                image = cached
                loadedID = requestID
                return
            }
            image = RouteMapSnapshotCache.workoutTraceImage(for: route, requestID: requestID)
            loadedID = requestID
            guard ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }
            let map = await RouteMapSnapshotCache.image(
                for: route, size: CGSize(width: 88, height: 88),
                requestID: mapID, compact: true
            )
            guard !Task.isCancelled, let map else { return }
            image = map
        }
    }
}
