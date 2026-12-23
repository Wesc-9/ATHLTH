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
    let usedIDs: Set<UUID>
    let exerciseCount: Int
    let onAdd: (ATHLTHTournamentExerciseSearchResult) -> Void
    let onSetUp: (ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void

    @State private var selection: Selection?
    @State private var targets: [ATHLTHTournamentExerciseSearchResult] = []
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0
    @State private var added: Set<UUID> = []

    init(activities: [ATHLTHTournamentActivity], activityOnly: Bool,
         start: (ATHLTHTournamentActivity, ATHLTHCardioChoice)?,
         usedIDs: Set<UUID>, exerciseCount: Int,
         onAdd: @escaping (ATHLTHTournamentExerciseSearchResult) -> Void,
         onSetUp: @escaping (ATHLTHTournamentActivity, ATHLTHCardioChoice) -> Void) {
        self.activities = activities
        self.activityOnly = activityOnly
        self.usedIDs = usedIDs
        self.exerciseCount = exerciseCount
        self.onAdd = onAdd
        self.onSetUp = onSetUp
        _selection = State(initialValue: start.map { Selection(activity: $0.0, choice: $0.1) })
    }

    private var chosen: Set<UUID> { usedIDs.union(added) }
    private var isFull: Bool { exerciseCount + added.subtracting(usedIDs).count >= 12 }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                Group {
                    if let selection {
                        targetPage(selection)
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
        .task(id: (selection?.activity.rawValue ?? "") + ":" + (selection?.choice.rawValue ?? "") + ":" + String(retry)) {
            await loadTargets()
        }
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
                if selection?.choice == .ordinary {
                    Text(ATHLTHLocalization.choose(english: "What decides the winner?", norwegian: "Hva avgjør hvem som vinner?"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Spacer(minLength: 8)
            if added.isEmpty {
                Button { dismiss() } label: { roundIcon("xmark") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
            } else {
                Button { dismiss() } label: {
                    Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 38)
                        .background(ATHLTHPlanDesign.ink, in: Capsule())
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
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
        // Outdoor targets come from the competition list, not the library.
        let available = entry != nil || (value.choice == .ordinary && !activityOnly)
        return Button {
            if activityOnly {
                onSetUp(value.activity, value.choice)
                dismiss()
            } else {
                withAnimation(.easeInOut(duration: 0.2)) { selection = value }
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
                Image(systemName: "chevron.right")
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
        .disabled(!available)
        .opacity(available ? 1 : 0.45)
        .accessibilityIdentifier("athlth-competition-cardio-" + value.activity.rawValue + "-" + value.choice.rawValue)
    }

    // MARK: Step 2

    @ViewBuilder
    private func targetPage(_ value: Selection) -> some View {
        if value.choice != .ordinary {
            setUpPage(value)
        } else if loading {
            ProgressView(ATHLTHLocalization.choose(english: "Loading targets", norwegian: "Henter mål"))
                .frame(maxWidth: .infinity, minHeight: 160)
        } else if failed {
            VStack(spacing: 10) {
                Text(ATHLTHLocalization.choose(english: "Could not load the targets.", norwegian: "Kunne ikke hente målene."))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button(ATHLTHLocalization.choose(english: "Try again", norwegian: "Prøv igjen")) { retry += 1 }
                    .fontWeight(.semibold)
                    .tint(ATHLTHPlanDesign.accentInk)
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 160)
        } else if targets.isEmpty {
            Text(ATHLTHLocalization.choose(english: "No approved targets are available.", norwegian: "Ingen godkjente mål er tilgjengelige."))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                targetGroup(ATHLTHLocalization.choose(english: "Fastest time", norwegian: "Raskest tid"), metric: "distance")
                targetGroup(ATHLTHLocalization.choose(english: "Longest distance", norwegian: "Lengst distanse"), metric: "duration")
                if isFull {
                    Text(ATHLTHLocalization.choose(english: "A competition can have up to 12 exercises.", norwegian: "En konkurranse kan ha opptil 12 øvelser."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
    }

    @ViewBuilder
    private func targetGroup(_ title: String, metric: String) -> some View {
        let items = Self.sorted(targets, metric: metric)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                groupTitle(title)
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        if item.id != items.first?.id { divider(leading: 16) }
                        targetRow(item)
                    }
                }
                .modifier(CardSurface())
            }
        }
    }

    /// Shortest target first; names would put 10 km before 3 km.
    static func sorted(_ items: [ATHLTHTournamentExerciseSearchResult], metric: String) -> [ATHLTHTournamentExerciseSearchResult] {
        items.filter { $0.metric == metric }.sorted { ($0.targetValue ?? 0, $0.name) < ($1.targetValue ?? 0, $1.name) }
    }

    private func targetRow(_ item: ATHLTHTournamentExerciseSearchResult) -> some View {
        let selected = chosen.contains(item.id)
        return Button {
            guard !selected, !isFull else { return }
            added.insert(item.id)
            onAdd(item)
        } label: {
            HStack(spacing: 12) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark" : "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.accentInk)
                    .frame(width: 32, height: 32)
                    .background(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.selectedSurface, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selected || isFull)
        .opacity(isFull && !selected ? 0.45 : 1)
        .accessibilityLabel(item.name + ". " + item.resultDescription)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func setUpPage(_ value: Selection) -> some View {
        let available = value.choice.libraryEntry(walking: value.walking, entries: exerciseLibrary.selectableExercises) != nil
        return VStack(alignment: .leading, spacing: 14) {
            Label(ATHLTHLocalization.choose(
                english: "Treadmill and incline can be set up and saved as a draft. They cannot be sent as an invitation yet.",
                norwegian: "Mølle og stigning kan settes opp og lagres som utkast. De kan ikke sendes som invitasjon ennå."),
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

    private func loadTargets() async {
        guard let selection, selection.choice == .ordinary else { return }
        loading = true
        failed = false
        targets = []
        do {
            let values = try await ATHLTHTournamentLobbyCloudService().searchCompetitionExercises(
                "", allowed: [selection.activity], browse: true, templatesOnly: true)
            guard !Task.isCancelled else { return }
            targets = values.filter { $0.activity == selection.activity && $0.hasSupportedMetric }
            loading = false
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            loading = false
        }
    }
}
