import SwiftUI

/// Running and walking for a competition: choose the activity, then the
/// target, in the same sheet.
struct ATHLTHCompetitionCardioPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    private struct Selection: Equatable {
        let activity: ATHLTHTournamentActivity
        let choice: ATHLTHCardioChoice
        var walking: Bool { activity == .walking }
    }

    let activities: [ATHLTHTournamentActivity]
    /// Intervals only need the activity; their own editor sets the target.
    let activityOnly: Bool
    let exerciseCount: Int
    /// Adds the exercise with a default target, changed later in the list.
    let onQuickAdd: (ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void
    let onSetUp: (ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void

    @State private var selection: Selection?

    init(activities: [ATHLTHTournamentActivity], activityOnly: Bool,
         start: (ATHLTHTournamentActivity, ATHLTHCardioChoice)?,
         exerciseCount: Int,
         onQuickAdd: @escaping (ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void,
         onSetUp: @escaping (ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void) {
        self.activities = activities
        self.activityOnly = activityOnly
        self.exerciseCount = exerciseCount
        self.onQuickAdd = onQuickAdd
        self.onSetUp = onSetUp
        _selection = State(initialValue: start.map { Selection(activity: $0.0, choice: $0.1) })
    }

    private var isFull: Bool { exerciseCount >= 12 }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                Group {
                    if let selection {
                        setUpPage(selection)
                    } else {
                        activityPage
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .id(selection?.activity.rawValue ?? "activities")
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .accessibilityAction(.escape) { dismiss() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if selection != nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selection = nil }
                } label: {
                    roundIcon("chevron.left")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Back to activities", norwegian: "Tilbake til aktiviteter"))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(selection.map { $0.choice.title(walking: $0.walking) }
                     ?? ATHLTHLocalization.choose(english: "Choose activity", norwegian: "Velg aktivitet"))
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: { roundIcon("xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: 520)
    }

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .frame(width: 34, height: 34)
            .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func groupTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Step 1

    private var activityPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(activities) { activity in
                VStack(alignment: .leading, spacing: 8) {
                    groupTitle(activity.title)
                    VStack(spacing: 0) {
                        ForEach(ATHLTHCardioChoice.allCases) { choice in
                            if choice != ATHLTHCardioChoice.allCases.first { divider(leading: 78) }
                            activityRow(.init(activity: activity, choice: choice))
                        }
                    }
                    .modifier(CardSurface())
                }
            }
        }
    }

    private func activityRow(_ value: Selection) -> some View {
        let entry = value.choice.libraryEntry(walking: value.walking, entries: exerciseLibrary.selectableExercises)
        // Outdoor running and walking need no library entry. Intervals use the same rows.
        let available = entry != nil || value.choice == .ordinary
        return Button {
            if activityOnly {
                onSetUp(value.activity, value.choice)
                dismiss()
            } else if value.choice == .incline {
                withAnimation(.easeInOut(duration: 0.2)) { selection = value }
            } else {
                onQuickAdd(value.activity, value.choice)
                dismiss()
            }
        } label: {
            HStack(spacing: 13) {
                Group {
                    if let entry, entry.imageStartURL != nil {
                        ExerciseArtwork(entry: entry, size: 52).equatable()
                    } else {
                        Image(systemName: value.choice.symbol(walking: value.walking))
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 52, height: 52)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .accessibilityHidden(true)
                Text(value.choice.title(walking: value.walking))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: activityOnly || value.choice == .incline ? "chevron.right" : "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk.opacity(0.7))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available || isFull)
        .opacity(available && !isFull ? 1 : 0.45)
        .accessibilityIdentifier("athlth-competition-cardio-" + value.activity.rawValue + "-" + value.choice.rawValue)
    }

    /// Shortest target first; names would put 10 km before 3 km.
    static func sorted(_ items: [ATHLTHTournamentExerciseSearchResult], metric: String) -> [ATHLTHTournamentExerciseSearchResult] {
        items.filter { $0.metric == metric }.sorted { ($0.targetValue ?? 0, $0.name) < ($1.targetValue ?? 0, $1.name) }
    }

    // MARK: Step 2, incline only

    private func setUpPage(_ value: Selection) -> some View {
        let available = value.choice.libraryEntry(walking: value.walking, entries: exerciseLibrary.selectableExercises) != nil
        return VStack(alignment: .leading, spacing: 14) {
            Label(ATHLTHLocalization.choose(
                english: "Incline can be set up and saved as a draft. It cannot be sent as an invitation yet.",
                norwegian: "Stigning kan settes opp og lagres som utkast. Det kan ikke sendes som invitasjon ennå."),
                  systemImage: "info.circle")
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            if !available {
                Text(ATHLTHLocalization.choose(english: "The exercise is not available in the library yet.", norwegian: "Øvelsen er ikke tilgjengelig i biblioteket ennå."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Button {
                onSetUp(value.activity, value.choice)
                dismiss()
            } label: {
                Text(ATHLTHLocalization.choose(english: "Set up target", norwegian: "Sett opp mål"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHPlanDesign.ink, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!available || isFull)
            .opacity(available && !isFull ? 1 : 0.45)
        }
        .padding(16)
        .modifier(CardSurface())
    }

    private func divider(leading: CGFloat) -> some View {
        Rectangle()
            .fill(ATHLTHPlanDesign.outline.opacity(0.7))
            .frame(height: 0.7)
            .padding(.leading, leading)
    }

    private struct CardSurface: ViewModifier {
        func body(content: Content) -> some View {
            content
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
        }
    }
}
