import SwiftUI

private extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}

private extension View {
}
