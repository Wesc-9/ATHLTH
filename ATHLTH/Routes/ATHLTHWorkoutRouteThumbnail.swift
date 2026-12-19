import SwiftUI
import UIKit

/// Cached 88-point bitmap of the actual route geometry. No interactive Map,
/// tile loading, animations or recurring GPS rendering in workout rows.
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
            image = RouteMapSnapshotCache.workoutTraceImage(for: route, requestID: requestID)
            loadedID = requestID
        }
    }
}
