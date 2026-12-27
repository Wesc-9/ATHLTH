import SwiftUI
import UIKit

/// A link to a public Club. Only the identifier is shared; the visitor must
/// sign in and the database still decides what they may see.
struct ATHLTHClubLink: Identifiable, Equatable {
    let id: UUID

    var appURL: URL { URL(string: "athlth://club/\(id.uuidString.lowercased())")! }

    /// Opens ATHLTH when it is installed, through the same page as profile links.
    var url: URL { URL(string: "https://athlth.com/p/?klubb=" + token)! }

    private var token: String {
        withUnsafeBytes(of: id.uuid) { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func parse(_ url: URL) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.fragment == nil, parts.user == nil, parts.password == nil, parts.port == nil,
              let host = parts.host?.lowercased() else { return nil }
        switch parts.scheme?.lowercased() {
        case "athlth":
            guard host == "club", parts.query == nil, parts.path.first == "/",
                  let id = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
            return .init(id: id)
        case "https":
            guard host == "athlth.com" || host == "www.athlth.com",
                  parts.path == "/p" || parts.path == "/p/",
                  let query = parts.query, query.hasPrefix("klubb="),
                  let id = uuid(from: String(query.dropFirst("klubb=".count))) else { return nil }
            return .init(id: id)
        default:
            return nil
        }
    }

    private static func uuid(from token: String) -> UUID? {
        guard token.count == 22 else { return nil }
        let base64 = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + "=="
        guard let data = Data(base64Encoded: base64), data.count == 16 else { return nil }
        let b = [UInt8](data)
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

/// The Club's code and link, for inviting people outside the app.
struct ATHLTHClubShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let club: CommunityGroupRecord
    @State private var code: UIImage?
    @State private var copied = false

    private var link: ATHLTHClubLink { .init(id: club.id) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text(club.name)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)

                    Group {
                        if let code {
                            Image(uiImage: code)
                                .resizable()
                                .scaledToFit()
                                .accessibilityLabel(ATHLTHLocalization.choose(english: "QR code for the Club", norwegian: "QR-kode til klubben"))
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: 280, minHeight: 220)

                    Text(ATHLTHLocalization.choose(
                        english: "Anyone with ATHLTH can scan the code or open the link to see the Club.",
                        norwegian: "Alle med ATHLTH kan skanne koden eller åpne lenken for å se klubben."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    ShareLink(item: link.url) {
                        Label(ATHLTHLocalization.choose(english: "Share link", norwegian: "Del lenke"),
                              systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(club.clubTheme.forest)
                    .controlSize(.large)

                    Button(copied
                           ? ATHLTHLocalization.choose(english: "Copied", norwegian: "Kopiert")
                           : ATHLTHLocalization.choose(english: "Copy link", norwegian: "Kopier lenke"),
                           systemImage: copied ? "checkmark" : "link") {
                        UIPasteboard.general.url = link.url
                        copied = true
                    }
                    .tint(club.clubTheme.forest)
                }
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Share club", norwegian: "Del klubben"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
                }
            }
            .task { code = ATHLTHShareQRCode.image(link.url.absoluteString) }
        }
        .presentationDetents([.large])
    }
}
