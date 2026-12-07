import SwiftUI

/// The same locked, single-recipient presentation is used when starting a
/// direct Challenge or Train Together flow from a friend's profile.
struct ATHLTHDirectParticipantRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let recipient: SocialProfileCard?
    let fallbackTitle: String
    let subtitle: String
    var onChange: (() -> Void)? = nil

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if let recipient {
                SocialAvatar(profile: recipient, size: 38)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 38, height: 38)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(recipient?.resolvedName ?? fallbackTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            .frame(maxWidth: .infinity, alignment: .leading)

            if let onChange {
                Button(action: onChange) {
                    Label(ATHLTHLocalization.choose(english: "Change", norwegian: "Bytt"),
                          systemImage: "arrow.left.arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-change-training-partner")
            } else {
                Image(systemName: "lock.shield.fill")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.accent)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Recipient locked", norwegian: "Mottaker låst"
                    ))
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: onChange == nil ? .combine : .contain)
    }
}
