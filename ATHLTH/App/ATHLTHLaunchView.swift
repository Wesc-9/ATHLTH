import SwiftUI

/// A very small logo on white, exactly like the start image iOS shows while the
/// app is opening (UILaunchScreen in project.yml), so the two cannot be told
/// apart.
struct ATHLTHLaunchView: View {
    /// How wide the logo is in the start image, in points.
    static let markWidth: CGFloat = 30

    var body: some View {
        ZStack {
            Color("LaunchBackground")
            Image("LaunchMark")
        }
        .ignoresSafeArea()
    }
}
