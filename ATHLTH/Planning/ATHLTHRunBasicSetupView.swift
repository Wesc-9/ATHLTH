import SwiftUI

/// One compact Basic layout for Quick Train and scratch planning.
/// The presentation owns no workout data and starts no workout itself.
struct ATHLTHRunBasicSetupView: View {
    @Binding var workoutName: String
    @Binding var mode: RunQuickStartMode
    @Binding var environment: RunEnvironment
    @Binding var date: Date

    var scheduleEditable = false
    /// For a planned scratch run, edit the date and structured workout here,
    /// not through the legacy scheduling sheet behind this builder.
    var workoutStepCount = 0
    var onEditWorkout: (() -> Void)? = nil
    var selectedRouteTitle: String? = nil
    var selectedRoute: TrainingRoute? = nil
    var structuredSteps: [WorkoutTemplateBlock] = []
    var selectedWorkoutTitle: String? = nil
    var onChooseRoute: (() -> Void)? = nil
    var onChooseWorkout: (() -> Void)? = nil
    var onChooseGoal: (() -> Void)? = nil
    var onChooseGhost: (() -> Void)? = nil
    var onChooseStandardMode: (() -> Void)? = nil
    var isGoalSelected = false
    var isGhostSelected = false
    /// Basic offers one simple coach toggle; Advanced owns the full rules.
    var audioCoachEnabled: Binding<Bool>? = nil

    @State private var confirmFreeReset = false
    private let ink = ATHLTHTrainDesign.ink
    private let bronze = ATHLTHTrainDesign.bronze

    private var suggestedName: String {
        switch mode {
        case .free:
            return ATHLTHLocalization.choose(
                english: "Free run", norwegian: "Fri løping"
            )
        case .route:
            return selectedRouteTitle ?? ATHLTHLocalization.choose(
                english: "Route run", norwegian: "Løping med rute"
            )
        case .structured:
            return selectedWorkoutTitle ?? ATHLTHLocalization.choose(
                english: "Running workout", norwegian: "Løpeøkt"
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            simpleRunCard

            Text(ATHLTHLocalization.choose(
                english: "Make it yours", norwegian: "Gjør økten til din"))
                .font(.headline)
                .foregroundStyle(ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                runTiles
            }

            if mode != .free || isGoalSelected || isGhostSelected {
                Button(role: .destructive) {
                    confirmFreeReset = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Return to free running", norwegian: "Tilbake til fri løping"),
                          systemImage: "arrow.uturn.backward")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("athlth-basic-free-hero")
            }

            if let audioCoachEnabled {
                Toggle(isOn: audioCoachEnabled) {
                    Label("ATHLTH Coach", systemImage: "waveform")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ink)
                }
                .tint(bronze)
                .frame(minHeight: 44)
                .padding(.horizontal, 14)
                .athlthTrainPaper()
                .accessibilityIdentifier("athlth-basic-audio-coach")
            }
        }
        .confirmationDialog(ATHLTHLocalization.choose(
            english: "Return to free training?", norwegian: "Gå tilbake til fri trening?"),
            isPresented: $confirmFreeReset, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Remove workout content", norwegian: "Fjern øktinnhold"), role: .destructive) {
                onChooseStandardMode?()
                mode = .free
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        }
        .onChange(of: environment) { _, value in
            if value != .outdoor && mode == .route {
                onChooseStandardMode?()
                mode = .free
            }
        }
    }

    private var simpleRunCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(ATHLTHLocalization.choose(
                english: "YOUR WORKOUT", norwegian: "DIN TRENINGSØKT"))
                .font(.caption.weight(.semibold))
                .tracking(1)
                .foregroundStyle(bronze)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(workoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? suggestedName : workoutName)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(ink)
                        .accessibilityAddTraits(.isHeader)
                    if mode == .free && !isGoalSelected && !isGhostSelected {
                        Text(ATHLTHLocalization.choose(
                            english: "Run at your own pace.", norwegian: "Løp i ditt eget tempo."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else if workoutStepCount > 0 {
                        Text(ATHLTHLocalization.format(
                            english: "%d steps", norwegian: "%d deløkter", workoutStepCount))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "figure.run")
                    .font(.largeTitle)
                    .foregroundStyle(bronze)
                    .accessibilityHidden(true)
            }

            ATHLTHRunEnvironmentDetailRow(environment: $environment)

            if selectedRoute != nil || !structuredSteps.isEmpty || isGoalSelected || isGhostSelected || mode != .free {
                Divider()
                ATHLTHRunModePreviewView(
                    mode: mode,
                    environment: environment,
                    route: selectedRoute,
                    workoutTitle: selectedWorkoutTitle,
                    steps: structuredSteps,
                    isGoalSelected: isGoalSelected,
                    isGhostSelected: isGhostSelected,
                    showsUnselectedLocation: false
                )
                .accessibilityIdentifier("athlth-quick-run-map-preview")
            }

            if scheduleEditable {
                Divider()
                DatePicker(
                    ATHLTHLocalization.choose(english: "Date", norwegian: "Dato"),
                    selection: $date,
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .accessibilityIdentifier("athlth-basic-run-planned-date")
                DatePicker(
                    ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                    selection: $date,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.compact)
                .accessibilityIdentifier("athlth-basic-run-planned-time")
            }

            if let onEditWorkout {
                Button(action: onEditWorkout) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Edit workout", norwegian: "Rediger økten"),
                        systemImage: "square.and.pencil"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(bronze)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-basic-run-edit-workout")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.7)
        }
        .accessibilityIdentifier("athlth-basic-run-summary")
    }

    @ViewBuilder
    private var runTiles: some View {
        ForEach(RunQuickStartMode.allCases.filter { $0 != .free }) { option in
            ATHLTHBasicActivityModeTile(
                title: option.title,
                subtitle: option == .route
                    ? ATHLTHLocalization.choose(
                        english: "Map and guidance", norwegian: "Kart og navigasjon"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Intervals and plans", norwegian: "Intervaller og økter"
                    ),
                symbol: option.icon,
                selected: mode == option && !isGoalSelected && !isGhostSelected
            ) {
                onChooseStandardMode?()
                if option == .route {
                    environment = .outdoor
                    onChooseRoute?()
                } else if option == .structured {
                    onChooseWorkout?()
                }
                mode = option
            }
        }
        if let onChooseGoal {
            ATHLTHBasicActivityModeTile(
                title: ATHLTHLocalization.choose(
                    english: "Goal-based", norwegian: "Målstyrt"
                ),
                subtitle: ATHLTHLocalization.choose(
                    english: "Combine distance, time, pace and pulse", norwegian: "Kombiner distanse, tid, tempo og puls"
                ),
                symbol: "target", selected: isGoalSelected,
                action: onChooseGoal
            )
        }
        if let onChooseGhost {
            ATHLTHBasicActivityModeTile(
                title: "Ghost Race",
                subtitle: ATHLTHLocalization.choose(
                    english: "Race your past self", norwegian: "Utfordre deg selv"
                ),
                symbol: "figure.run.circle", selected: isGhostSelected,
                action: onChooseGhost
            )
        }
    }

}

 
/// Compact run-environment choice for the Workout Details card.
/// Keeps the three existing recording environments rather than creating
/// a competing GPS/Watch workout mode.
struct ATHLTHRunEnvironmentDetailRow: View {
    @Binding var environment: RunEnvironment

    var body: some View {
        HStack(spacing: 10) {
            Label(
                ATHLTHLocalization.choose(
                    english: "Running environment", norwegian: "Løpemiljø"
                ),
                systemImage: "figure.run"
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(ATHLTHTrainDesign.ink)

            Spacer(minLength: 8)

            Picker(
                ATHLTHLocalization.choose(
                    english: "Running environment", norwegian: "Løpemiljø"
                ),
                selection: $environment
            ) {
                ForEach(RunEnvironment.allCases) { option in
                    Label(option.title, systemImage: option.systemImage)
                        .tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(ATHLTHTrainDesign.bronze)
            .accessibilityIdentifier("athlth-run-environment-detail-picker")
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 12)
        .background(
            ATHLTHPlanDesign.canvas,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }
}

/// Single Simple free-training card used by strength and other activities.
/// The callback continues to use the existing launch or selection path.
struct ATHLTHBasicActivityHero: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isSelected: Bool
    var actionTitle: String? = nil
    var showsAction = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                Text(ATHLTHLocalization.choose(
                    english: "YOUR WORKOUT", norwegian: "DIN TRENINGSØKT"))
                    .font(.caption.weight(.semibold))
                    .tracking(1)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(.largeTitle.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: symbol)
                        .font(.largeTitle)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .accessibilityHidden(true)
                }
                if showsAction {
                    Label(actionTitle ?? ATHLTHLocalization.choose(
                        english: "Choose free training", norwegian: "Velg fri trening"
                    ), systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.horizontal, 12)
                    .background(ATHLTHTrainDesign.ink, in: RoundedRectangle(cornerRadius: 15))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 24))
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(isSelected ? ATHLTHTrainDesign.bronze : ATHLTHPlanDesign.outline,
                                  lineWidth: isSelected ? 1.2 : 0.7)
            }
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("athlth-basic-free-hero")
    }
}

struct ATHLTHBasicActivityModeTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let selected: Bool
    var asNavigationLabel = false
    let action: () -> Void

    @ViewBuilder
    var body: some View {
        if asNavigationLabel {
            tileContent
        } else {
            Button(action: action) { tileContent }
                .buttonStyle(.plain)
        }
    }

    private var tileContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol)
                    .font(.title2)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "plus")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        .background(selected ? ATHLTHPlanDesign.selectedSurface : .white,
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: selected ? 1.2 : 0.7)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
