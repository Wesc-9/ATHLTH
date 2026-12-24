import SwiftUI

/// The header artwork an account has chosen. Nothing chosen means the standard
/// header, so it is never saved by name: an older app would not have the image.
enum ATHLTHProfileHeaderArtwork {
    static let standard = "ATHLTHProfileHeader"

    static func name(_ stored: String?) -> String {
        guard let stored, !stored.isEmpty else { return standard }
        return stored
    }

    /// What to save for a choice in the picker.
    static func stored(_ choice: String) -> String? {
        choice == standard ? nil : choice
    }

    /// `HomeHero` is reserved for Home, and the account service rejects it.
    static let choices = [
        standard, "ConversationStadiumHero", "GoalRunning", "ConversationGymHeroUnbranded",
        "ProfileHero", "GoalMountain", "TrainHero", "GoalAdventure",
        "GoalRecovery", "StudioMountainSunrise"
    ]

    static func title(_ choice: String) -> String {
        switch choice {
        case standard: return ATHLTHLocalization.choose(english: "Weight plate", norwegian: "Vektskive")
        case "ConversationStadiumHero": return ATHLTHLocalization.choose(english: "Stadium", norwegian: "Stadion")
        case "GoalRunning": return ATHLTHLocalization.choose(english: "Running track", norwegian: "Løpebane")
        case "ConversationGymHeroUnbranded": return ATHLTHLocalization.choose(english: "Gym", norwegian: "Treningsrom")
        case "ProfileHero": return ATHLTHLocalization.choose(english: "Sunrise", norwegian: "Soloppgang")
        case "GoalMountain": return ATHLTHLocalization.choose(english: "Mountains", norwegian: "Fjelltopp")
        case "TrainHero": return ATHLTHLocalization.choose(english: "Ready to train", norwegian: "Klar for trening")
        case "GoalAdventure": return ATHLTHLocalization.choose(english: "Coast", norwegian: "Kyst")
        case "GoalRecovery": return ATHLTHLocalization.choose(english: "Calm", norwegian: "Ro")
        case "StudioMountainSunrise": return ATHLTHLocalization.choose(english: "Winter", norwegian: "Vinter")
        default: return ATHLTHLocalization.choose(english: "Image", norwegian: "Bilde")
        }
    }
}

enum ATHLTHProfileVisitorText {
    /// First name only, or the whole handle when there is no name.
    static func shortName(_ name: String) -> String {
        guard !name.hasPrefix("@") else { return name }
        return name.split(separator: " ").first.map(String.init) ?? name
    }

    static func memberSince(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: ATHLTHLocalization.choose(english: "en", norwegian: "nb_NO"))
        formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        let month = formatter.string(from: date)
        return ATHLTHLocalization.choose(english: "Member since \(month)", norwegian: "Medlem siden \(month)")
    }

    static func followers(_ count: Int) -> String {
        count == 1
            ? ATHLTHLocalization.choose(english: "Follower", norwegian: "Følger")
            : ATHLTHLocalization.choose(english: "Followers", norwegian: "Følgere")
    }

    static func friendsExplanation(name: String, isFollowing: Bool) -> String {
        let name = shortName(name)
        return isFollowing
            ? ATHLTHLocalization.choose(
                english: "You follow \(name). When \(name) follows you back, you see what is shared with friends.",
                norwegian: "Du følger \(name). Når \(name) følger deg tilbake, ser du det som deles med venner.")
            : ATHLTHLocalization.choose(
                english: "Follow \(name). When \(name) follows you back, you see what is shared with friends.",
                norwegian: "Følg \(name). Når \(name) følger deg tilbake, ser du det som deles med venner.")
    }
}

/// Most trained across the full width. Only as tall as its rows, so a new
/// profile never shows a large empty card.
struct ATHLTHProfileWideTopCard: View {
    let rows: [ATHLTHProfileTopRow]

    var body: some View {
        let top = Array(rows.prefix(3))
        let highest = max(1, top.map(\.count).max() ?? 1)
        VStack(alignment: .leading, spacing: 11) {
            Text(ATHLTHProfileSharedSection.mostTrained.title)
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if top.isEmpty {
                Text(ATHLTHLocalization.choose(english: "No workouts yet", norwegian: "Ingen økter ennå"))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    ForEach(top) { item in
                        GridRow {
                            Text(item.title).font(.footnote).lineLimit(1)
                                .accessibilityHidden(true)
                            Capsule()
                                .fill(ATHLTHPlanDesign.accentInk.opacity(0.10))
                                .frame(height: 5)
                                .overlay {
                                    GeometryReader { proxy in
                                        Capsule()
                                            .fill(ATHLTHPlanDesign.accentInk)
                                            .frame(width: proxy.size.width * CGFloat(item.count) / CGFloat(highest))
                                    }
                                }
                                .accessibilityHidden(true)
                            Text(item.count.formatted())
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .accessibilityLabel(item.title)
                                .accessibilityValue(item.count.formatted())
                                .gridColumnAlignment(.trailing)
                        }
                    }
                }
            }
        }
        .athlthProfileVisitorCard()
    }
}

/// The same four places for everyone, so the card never reveals which
/// sections this athlete has hidden or left empty.
struct ATHLTHProfileFriendsOnlyCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let name: String
    let isFollowing: Bool

    private var sections: [String] {
        [
            ATHLTHProfileSharedSection.achievements.title,
            ATHLTHLocalization.choose(english: "Gear", norwegian: "Utstyr"),
            ATHLTHLocalization.choose(english: "Competitions", norwegian: "Konkurranser"),
            ATHLTHLocalization.choose(english: "Workouts and photos", norwegian: "Økter og bilder")
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ATHLTHLocalization.choose(english: "See more as friends", norwegian: "Se mer når dere er venner"))
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(ATHLTHProfileVisitorText.friendsExplanation(name: name, isFollowing: isFollowing))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                spacing: 8
            ) {
                ForEach(sections, id: \.self) { section in
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(ATHLTHTrainDesign.gold)
                            .accessibilityHidden(true)
                        Text(section)
                            .font(.footnote)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 40)
                    .background(ATHLTHPlanDesign.accentInk.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 9)
        }
        .athlthProfileVisitorCard()
    }
}

private extension View {
    func athlthProfileVisitorCard() -> some View {
        foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(ATHLTHTrainDesign.paper)
                    .shadow(color: ATHLTHPlanDesign.accentInk.opacity(0.07), radius: 8, y: 4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.14), lineWidth: 1)
            }
    }
}
