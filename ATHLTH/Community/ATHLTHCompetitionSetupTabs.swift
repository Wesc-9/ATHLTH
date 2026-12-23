import SwiftUI

/// The competition form in three steps instead of one long page.
enum ATHLTHCompetitionSetupTab: String, CaseIterable, Identifiable {
    case participants, exercises, rules
    var id: String { rawValue }

    func title(isDuel: Bool) -> String {
        switch self {
        case .participants:
            return isDuel
                ? ATHLTHLocalization.choose(english: "Opponent", norwegian: "Utfordrer")
                : ATHLTHLocalization.choose(english: "Opponents", norwegian: "Utfordrere")
        case .exercises: return ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
        case .rules: return ATHLTHLocalization.choose(english: "Rules", norwegian: "Regler")
        }
    }

    /// First card in the tab, so a saved draft reopens in the same tab.
    var firstScrollID: String {
        switch self {
        case .participants: return "title"
        case .exercises: return "activities"
        case .rules: return "authority"
        }
    }

    static func available(hasParticipants: Bool) -> [Self] {
        hasParticipants ? allCases : [.exercises, .rules]
    }

    /// Drafts saved before the tabs existed only know which card was visible.
    static func containing(scrollID: String, isDuel: Bool) -> Self? {
        switch scrollID {
        case "title", "format", "participants", "season": return .participants
        case "activities", "exercises", "template", "exercise-rules": return .exercises
        case "capture": return isDuel ? .rules : .exercises
        case "authority", "scoring", "timing", "advanced", "pre-start-warmup", "groups": return .rules
        default: return nil
        }
    }
}

struct ATHLTHCompetitionSetupTabBar: View {
    struct Item: Identifiable {
        let tab: ATHLTHCompetitionSetupTab
        let title: String
        let detail: String
        let ready: Bool
        var id: String { tab.id }
    }

    let items: [Item]
    let selection: ATHLTHCompetitionSetupTab
    let onSelect: (ATHLTHCompetitionSetupTab) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                let active = item.tab == selection
                Button { onSelect(item.tab) } label: {
                    VStack(spacing: 3) {
                        Text(item.title)
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                        HStack(spacing: 3) {
                            if item.ready {
                                Image(systemName: "checkmark.circle.fill").imageScale(.small)
                            }
                            Text(item.detail).monospacedDigit()
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(item.ready ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(ATHLTHPlanDesign.surface)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.28), lineWidth: 0.9)
                                }
                                .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? [.isSelected] : [])
                .accessibilityIdentifier("athlth-competition-tab-" + item.tab.rawValue)
            }
        }
        .padding(4)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.7), lineWidth: 0.7)
                .allowsHitTesting(false)
        }
    }
}
