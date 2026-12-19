import SwiftUI

/// Compact profile-only record shelf. Editing and record values remain owned
/// by the existing record catalogue and picker.
struct ATHLTHProfileRecordShelf<Content: View>: View {
    let destination: AnyView
    let content: Content
    let embedded: Bool

    init(destination: AnyView, embedded: Bool = false, @ViewBuilder content: () -> Content) {
        self.destination = destination
        self.embedded = embedded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "rosette")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 33, height: 33)
                    .background(
                        ATHLTHTheme.premiumGoldSoft.opacity(0.58),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                Text(ATHLTHLocalization.choose(
                    english: "Personal records", norwegian: "Personlige rekorder"
                ))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)

                Spacer(minLength: 8)

                NavigationLink {
                    destination
                } label: {
                    HStack(spacing: 4) {
                        Text(ATHLTHLocalization.choose(english: "See all", norwegian: "Se alle"))
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }

            content
        }
        .padding(embedded ? 0 : 12)
        .background {
            if !embedded {
                RoundedRectangle(cornerRadius: 21).fill(ATHLTHPlanDesign.selectedSurface)
            }
        }
    }
}
