import SwiftUI

/// Shared visual identity for a real club and the live creation preview.
struct ATHLTHClubHeroChip: Identifiable {
    let title: String
    let icon: String
    var id: String { icon }
    static func visibility(isPrivate: Bool) -> ATHLTHClubHeroChip {
        ATHLTHClubHeroChip(
            title: isPrivate
                ? ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
                : ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig"),
            icon: isPrivate ? "lock.fill" : "globe"
        )
    }
}

struct ATHLTHClubHeroShade: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.black.opacity(0.05), Color.black.opacity(0.20), Color.black.opacity(0.72)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Color.black.opacity(0.42), Color.clear],
                           startPoint: .leading, endPoint: .trailing)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ATHLTHClubHeroFallback: View {
    var colors = [ATHLTHTheme.primaryAction, ATHLTHPlanDesign.accentInk]

    var body: some View {
        LinearGradient(colors: colors,
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct ATHLTHClubHeroAvatarFallback: View {
    var body: some View {
        Image(systemName: "person.3.fill")
            .font(.system(size: 31, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ATHLTHClubHeroFallback())
    }
}

struct ATHLTHClubHeroAvatar<Content: View>: View {
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    var body: some View {
        content()
            .frame(width: 76, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.90), lineWidth: 2)
            }
            .shadow(color: Color.black.opacity(0.20), radius: 12, y: 5)
            .accessibilityHidden(true)
    }
}

struct ATHLTHClubHeroIdentity<Avatar: View>: View {
    let name: String
    let summary: String
    let chips: [ATHLTHClubHeroChip]
    let avatar: () -> Avatar

    init(name: String, summary: String, chips: [ATHLTHClubHeroChip], @ViewBuilder avatar: @escaping () -> Avatar) {
        self.name = name; self.summary = summary; self.chips = chips; self.avatar = avatar
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            avatar().layoutPriority(1)
            VStack(alignment: .leading, spacing: 5) {
                Text(name)
                    .font(.system(size: 31, weight: .medium, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
                    .shadow(color: .black.opacity(0.20), radius: 4, y: 1)
                    .accessibilityAddTraits(.isHeader)
                if !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(summary).font(.subheadline)
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(2)
                }
                if !chips.isEmpty {
                    HStack(spacing: 7) {
                        ForEach(chips) { chip in
                            Label(chip.title, systemImage: chip.icon)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.24), in: Capsule())
                                .overlay { Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.7) }
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).clipped()
            Spacer(minLength: 0)
        }
    }


}
