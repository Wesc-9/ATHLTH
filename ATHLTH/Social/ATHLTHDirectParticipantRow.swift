import SwiftUI

/// The same locked, single-recipient presentation is used when starting a
/// direct Challenge or Train Together flow from a friend's profile.
struct ATHLTHDirectParticipantRow: View {
    let recipient: SocialProfileCard?
    let fallbackTitle: String
    let subtitle: String
    var onChange: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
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
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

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

/// The athlete's own place among the participants: a very small row above the others.
struct ATHLTHMeParticipantRow: View {
    var organizer = true
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(spacing: 8) {
            picture
                .frame(width: 22, height: 22)
                .clipShape(Circle())
                .accessibilityHidden(true)
            Text(organizer
                 ? ATHLTHLocalization.choose(english: "You (organiser)", norwegian: "Du (arrangør)")
                 : ATHLTHLocalization.choose(english: "You", norwegian: "Du"))
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-participant-me")
    }

    @ViewBuilder private var picture: some View {
        if let url = session.profile.avatarURL {
            ATHLTHStorageImage(url: url,
                maxPixelSize: ATHLTHAvatarPixelPolicy.pixels(points: 22, scale: displayScale)) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable()
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
    }
}
