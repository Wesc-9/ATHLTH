import SwiftUI

/// Photo-led goal selector shown after the user chooses Simple or Advanced.
/// It writes to the existing plan focus and goal; no parallel plan model.
enum ATHLTHPlanGoalArea: String, CaseIterable, Identifiable {
    case running, strength, general, specific

    var id: Self { self }

    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .general: return ATHLTHLocalization.choose(english: "General", norwegian: "Generelt")
        case .specific: return ATHLTHLocalization.choose(english: "Specific goal", norwegian: "Spesifikt mål")
        }
    }

    var subtitle: String {
        switch self {
        case .running:
            return ATHLTHLocalization.choose(
                english: "Run faster, farther or build endurance.",
                norwegian: "Bli raskere, løp lenger eller bygg utholdenhet."
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Build muscle and become stronger.",
                norwegian: "Bygg muskler, bli sterkere og mer robust."
            )
        case .general:
            return ATHLTHLocalization.choose(
                english: "A balanced plan with different activities.",
                norwegian: "En balansert plan med ulike treningsformer."
            )
        case .specific:
            return ATHLTHLocalization.choose(
                english: "Prepare for an event or a concrete target.",
                norwegian: "Forbered deg til et spesifikt løp, event eller test."
            )
        }
    }

    var imageName: String {
        switch self {
        case .running: return "GoalRunning"
        case .strength: return "ATHLTHStrengthTeam"
        case .general: return "GoalRecovery"
        case .specific: return "GoalAdventure"
        }
    }

    var icon: String {
        switch self {
        case .running: return "figure.run"
        case .strength: return "dumbbell"
        case .general: return "chart.bar.fill"
        case .specific: return "trophy"
        }
    }
}

/// One item in the compact radio-list. Each is backed by a real saved
/// TrainingPlanFocus and TrainingPlanGoalType, not illustrative fake data.
struct ATHLTHPlanGoalOption: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let focus: TrainingPlanFocus
    let goal: TrainingPlanGoalType

    /// Each goal choice must resolve to a truthful tracking metric. Not
    /// every objective is a weight PR or distance target; unsupported
    /// measurements remain manual instead of inventing automatic progress.
    static func linkedCategory(
        for area: ATHLTHPlanGoalArea, choice: String
    ) -> GoalCategory {
        switch area {
        case .running:
            switch choice {
            case "power", "wellness": return .consistency
            case "speed": return .custom
            default: return .endurance
            }
        case .strength:
            switch choice {
            case "power", "maintain": return .strength
            case "return": return .consistency
            case "muscle", "fitness": return .custom
            default: return .custom
            }
        case .general:
            switch choice {
            case "fitness": return .endurance
            case "wellness": return .recovery
            default: return .consistency
            }
        case .specific:
            switch choice {
            case "event": return .event
            case "distance": return .endurance
            case "power": return .strength
            case "speed", "fitness": return .custom
            default: return .custom
            }
        }
    }

    static func options(for area: ATHLTHPlanGoalArea) -> [Self] {
        func option(
            _ id: String, _ norwegian: String, _ english: String,
            _ noDetail: String, _ enDetail: String,
            _ icon: String, _ focus: TrainingPlanFocus,
            _ goal: TrainingPlanGoalType
        ) -> Self {
            Self(
                id: id,
                title: ATHLTHLocalization.choose(english: english, norwegian: norwegian),
                subtitle: ATHLTHLocalization.choose(english: enDetail, norwegian: noDetail),
                icon: icon, focus: focus, goal: goal
            )
        }

        switch area {
        case .running:
            return [
                option("fitness", "Bedre kondisjon", "Better fitness",
                       "Øk utholdenhet og generell form.", "Improve endurance and fitness.",
                       "target", .running, .improveFitness),
                option("speed", "Raskere tider", "Faster times",
                       "Forbedre tempo og løpsøkonomi.", "Improve pace and running efficiency.",
                       "stopwatch", .running, .runFaster),
                option("distance", "Løpe lenger", "Run farther",
                       "Bygg opp distanse og utholdenhet.", "Build running distance and endurance.",
                       "mountain.2", .endurance, .improveFitness),
                option("power", "Løpe regelmessig", "Run consistently",
                       "Få en fast løperutine.", "Develop a consistent running routine.",
                       "calendar", .running, .maintain),
                option("wellness", "Tilbake til løping", "Return to running",
                       "Bygg opp løpingen gradvis etter pause.", "Build back gradually after time away.",
                       "arrow.counterclockwise", .running, .returnAfterBreak)
            ]
        case .strength:
            return [
                // Keep the IDs stable so previously saved plan drafts decode.
                // Muscle growth is a targeted hypertrophy goal; a weight
                // target is an objectively measured single-exercise goal.
                option("power", "Nå en målvekt i en øvelse", "Reach a lift target",
                       "Velg en øvelse og en konkret vekt i kilo.",
                       "Choose an exercise and a specific weight in kilograms.",
                       "scalemass", .strength, .getStronger),
                option("muscle", "Bygge muskler", "Build muscle",
                       "Velg muskelgruppe eller øvelse du vil prioritere.",
                       "Choose a muscle group or exercise to prioritize.",
                       "figure.strengthtraining.traditional", .hypertrophy, .buildMuscle),
                option("fitness", "Øke styrkeutholdenheten", "Improve muscular endurance",
                       "Jobb mot flere repetisjoner med god teknikk.",
                       "Build capacity for more repetitions with good technique.",
                       "chart.bar.fill", .hybrid, .improveFitness),
                option("maintain", "Beholde styrken", "Maintain strength",
                       "Ta vare på nivået du har.", "Maintain the strength you have.",
                       "checkmark.shield", .strength, .maintain),
                option("return", "Tilbake etter pause", "Return after a break",
                       "Kom gradvis og trygt i gang.", "Build up gradually again.",
                       "arrow.counterclockwise", .strength, .returnAfterBreak)
            ]
        case .general:
            return [
                option("fitness", "Bedre kondisjon", "Better fitness",
                       "Få mer overskudd i hverdagen.", "Feel fitter in everyday life.",
                       "target", .generalFitness, .improveFitness),
                option("balance", "Variert trening", "Balanced training",
                       "Kombiner styrke og kondisjon.", "Combine strength and cardio.",
                       "figure.mixed.cardio", .hybrid, .improveFitness),
                option("wellness", "Bedre restitusjon", "Better recovery",
                       "Prioriter søvn og restitusjon mellom øktene.",
                       "Prioritize sleep and recovery between sessions.",
                       "moon.stars", .generalFitness, .improveFitness),
                option("maintain", "Holde meg i form", "Stay in shape",
                       "Vedlikehold formen over tid.", "Maintain your fitness.",
                       "heart", .generalFitness, .maintain),
                option("return", "Komme i gang igjen", "Get back into it",
                       "Finn tilbake til treningsrutinen.", "Get back into your routine.",
                       "arrow.counterclockwise", .generalFitness, .returnAfterBreak)
            ]
        case .specific:
            return [
                option("event", "Gjennomføre et løp", "Complete an event",
                       "Bygg formen mot et bestemt løp.", "Train towards a specific event.",
                       "trophy", .running, .raceReady),
                option("speed", "Sette ny personlig rekord", "Set a new record",
                       "Jobb målrettet mot raskere tid.", "Aim for a faster time.",
                       "stopwatch", .running, .runFaster),
                option("distance", "Mestre en ny distanse", "Reach a new distance",
                       "Øk utholdenheten steg for steg.", "Build distance step by step.",
                       "mountain.2", .endurance, .raceReady),
                option("power", "Nå et styrkemål", "Reach a strength target",
                       "Utvikle deg mot et bestemt løft.", "Build towards a strength target.",
                       "dumbbell", .strength, .getStronger),
                option("fitness", "Klar for en fysisk test", "Prepare for a fitness test",
                       "Tren mot et konkret resultat.", "Train for a clear result.",
                       "target", .hybrid, .improveFitness)
            ]
        }
    }
}

/// The live Plan creation goal screen. All selections are driven by the
/// wizard's existing bindings and persist as TrainingPlanFocus/GoalType.
/// This is presentation only: it introduces no alternate creation path.
struct ATHLTHPlanGoalEntryView: View {
    let area: ATHLTHPlanGoalArea
    let selectedChoice: String
    let onChooseArea: (ATHLTHPlanGoalArea) -> Void
    let onChooseGoal: (ATHLTHPlanGoalOption) -> Void
    var onChooseNoGoal: () -> Void = {}
    @Environment(\.horizontalSizeClass) private var widthClass

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingAllCategories = false

    private let canvas = ATHLTHTrainDesign.canvas
    private let ink = ATHLTHTrainDesign.ink
    private let muted = ATHLTHTrainDesign.secondary
    private let gold = ATHLTHTrainDesign.gold
    private let bronze = ATHLTHTrainDesign.bronze
    private let divider = ATHLTHTrainDesign.rule

    private var wide: Bool { widthClass == .regular }

    private var hasFocusedCategory: Bool {
        !showingAllCategories && !selectedChoice.isEmpty && selectedChoice != "none"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: wide ? 18 : 15) {
            if hasFocusedCategory, let chosen = ATHLTHPlanGoalOption.options(for: area)
                .first(where: { $0.id == selectedChoice }) {
                goalSelectionPreview(chosen)
            } else {
                referenceHero
            }
            if hasFocusedCategory {
                selectedCategoryRow
                mainGoalList
            } else {
            Button {
                showingAllCategories = false
                onChooseNoGoal()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "calendar")
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ATHLTHLocalization.choose(english: "No specific goal", norwegian: "Ingen spesifikke mål"))
                            .font(.headline)
                        Text(ATHLTHLocalization.choose(english: "Build a plan freely, without linking a goal or event.", norwegian: "Bygg planen fritt uten å knytte den til et mål eller arrangement."))
                            .font(.subheadline)
                    }
                    Spacer()
                    Image(systemName: selectedChoice == "none" ? "checkmark.circle.fill" : "circle")
                }
                .foregroundStyle(bronze)
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18).strokeBorder(
                        selectedChoice == "none" ? bronze : divider.opacity(0.4))
                        .allowsHitTesting(false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selectedChoice == "none" ? .isSelected : [])
            categoryGrid
            }
        }
        .frame(maxWidth: widthClass == .regular ? .infinity : ATHLTHPlanDesign.maxContentWidth)
    }

    private var selectedCategoryRow: some View {
        Button {
            showingAllCategories = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: area.icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(bronze, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "GOAL TYPE", norwegian: "MÅLTYPE"))
                        .font(.caption2.weight(.semibold))
                        .tracking(1)
                        .foregroundStyle(muted)
                    Text(area.title)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ink)
                }
                Spacer(minLength: 4)
                Label(ATHLTHLocalization.choose(english: "Change goal type", norwegian: "Bytt måltype"),
                      systemImage: "arrow.left.arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(bronze)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 19))
            .overlay {
                RoundedRectangle(cornerRadius: 19)
                    .strokeBorder(divider.opacity(0.4), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-plan-change-goal-type")
        .accessibilityHint(ATHLTHLocalization.choose(english: "Show all goal types without deleting the current choice.", norwegian: "Vis alle måltyper uten å slette valget ditt."))
    }

    // Warm charcoal editorial cover with a controlled fade behind light copy.
    // All photographic layers are decorative and cannot intercept navigation.
    private var referenceHero: some View {
        ZStack(alignment: .leading) {
            GeometryReader { geometry in
                Image("ATHLTHTrackTeam")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .accessibilityHidden(true)
            }
            .allowsHitTesting(false)

            Color(red: 0.15, green: 0.12, blue: 0.09)
                .opacity(0.24)
                .allowsHitTesting(false)

            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.12, green: 0.10, blue: 0.08), location: 0),
                    .init(color: Color(red: 0.15, green: 0.12, blue: 0.09).opacity(0.94), location: 0.28),
                    .init(color: .black.opacity(0.66), location: 0.51),
                    .init(color: .black.opacity(0.16), location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .allowsHitTesting(false)

            LinearGradient(colors: [.clear, .black.opacity(0.22)],
                           startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 9) {
                Text(ATHLTHLocalization.choose(
                    english: "BUILD YOUR PLAN",
                    norwegian: "BYGG DIN PLAN"
                ))
                .font(.system(size: 10, weight: .semibold))
                .tracking(2.6)
                .foregroundStyle(.white.opacity(0.83))

                Text(ATHLTHLocalization.choose(
                    english: "What is your goal?",
                    norwegian: "Hva er målet ditt?"
                ))
                .font(.system(
                    size: dynamicTypeSize.isAccessibilitySize ? 32 : (wide ? 42 : 36),
                    weight: .regular, design: .serif
                ))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

                Text(ATHLTHLocalization.choose(
                    english: "Choose the main focus for your plan.",
                    norwegian: "Velg hovedfokus for planen din."
                ))
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.83))
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, wide ? 26 : 19)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 220 : (wide ? 184 : 148))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var categoryGrid: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                ForEach(ATHLTHPlanGoalArea.allCases) { item in
                    categoryCard(item)
                }
            }
        } else {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: wide ? 14 : 10),
                    GridItem(.flexible(), spacing: wide ? 14 : 10)
                ],
                spacing: wide ? 14 : 10
            ) {
                ForEach(ATHLTHPlanGoalArea.allCases) { item in
                    categoryCard(item)
                }
            }
        }
    }

    private func categoryCard(_ item: ATHLTHPlanGoalArea) -> some View {
        let isSelected = area == item && !selectedChoice.isEmpty && selectedChoice != "none"
        return Button {
            // Reopening the same category must not erase an existing goal draft.
            showingAllCategories = false
            if !isSelected { onChooseArea(item) }
        } label: {
            ZStack(alignment: .topLeading) {
                GeometryReader { bounds in
                    Image(item.imageName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
                .allowsHitTesting(false)

                Color(red: 0.18, green: 0.13, blue: 0.09)
                    .opacity(0.11)
                    .allowsHitTesting(false)

                LinearGradient(
                    stops: [
                        .init(color: canvas, location: 0),
                        .init(color: canvas.opacity(0.97), location: 0.26),
                        .init(color: canvas.opacity(0.89), location: 0.44),
                        .init(color: canvas.opacity(0.36), location: 0.75),
                        .init(color: canvas.opacity(0.03), location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .allowsHitTesting(false)

                // The title and text always stand on a light surface, also
                // where the picture behind them is dark.
                LinearGradient(
                    stops: [
                        .init(color: canvas.opacity(0), location: 0.24),
                        .init(color: canvas.opacity(0.80), location: 0.50),
                        .init(color: canvas.opacity(0.95), location: 0.68),
                        .init(color: canvas.opacity(0.97), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: wide ? 8 : 6) {
                    Image(systemName: item.icon)
                        .font(.system(size: wide ? 23 : 20, weight: .medium))
                        .foregroundStyle(isSelected ? .white : bronze)
                        .frame(width: wide ? 44 : 39, height: wide ? 44 : 39)
                        .background(
                            isSelected ? gold : ATHLTHTrainDesign.paleGold.opacity(0.72),
                            in: Circle()
                        )
                        .accessibilityHidden(true)

                    Spacer(minLength: 4)

                    Text(item.title)
                        .font(.system(size: wide ? 26 : 22, weight: .semibold, design: .serif))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Text(item.subtitle)
                        .font(.system(size: wide ? 14 : 12))
                        .foregroundStyle(muted)
                        .multilineTextAlignment(.leading)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 3)
                        .frame(maxWidth: wide ? 270 : .infinity, minHeight: wide ? 34 : 32, alignment: .topLeading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(wide ? 17 : 12)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(gold, in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .topTrailing)
                        .padding(10)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 205 : (wide ? 172 : 142))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isSelected ? bronze.opacity(0.88) : divider.opacity(0.35),
                        lineWidth: isSelected ? 1.3 : 0.65
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: bronze.opacity(0.07), radius: 12, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title + ". " + item.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Select this training focus.",
            norwegian: "Velg dette treningsfokuset."
        ))
    }

    /// A read-only preview on step 1. Goal image, own name, exercise and
    /// muscle targeting are edited on the next step, never in this selector.
    private func goalSelectionPreview(_ option: ATHLTHPlanGoalOption) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { bounds in
                    Image(area.imageName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: bounds.size.width,
                               height: bounds.size.height)
                        .clipped()
                        .overlay {
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.59)],
                                startPoint: .center, endPoint: .bottom
                            )
                        }
                }
                .frame(height: dynamicTypeSize.isAccessibilitySize ? 230 : (wide ? 210 : 184))
                VStack(alignment: .leading, spacing: 4) {
                    Text(ATHLTHLocalization.choose(
                        english: "YOUR GOAL · PREVIEW", norwegian: "DITT MÅL · FORHÅNDSVISNING"
                    ))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.3)
                    Text(option.title)
                        .font(.system(size: 29, weight: .medium, design: .serif))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(.white)
                .padding(16)
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(divider.opacity(0.40), lineWidth: 0.75)
        }
        .accessibilityElement(children: .combine)
    }

    private var mainGoalList: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(ATHLTHLocalization.choose(
                english: "WHAT'S YOUR MAIN GOAL?",
                norwegian: "HVA ER DITT HOVEDMÅL?"
            ))
            .font(.system(size: 10, weight: .semibold))
            .tracking(2.2)
            .foregroundStyle(muted)
            .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                let options = ATHLTHPlanGoalOption.options(for: area)
                ForEach(options.indices, id: \.self) { index in
                    mainGoalRow(options[index])
                    if index < options.count - 1 {
                        Rectangle()
                            .fill(divider.opacity(0.32))
                            .frame(height: 0.6)
                            .padding(.horizontal, 12)
                    }
                }
            }
            .background(
                .white.opacity(0.93),
                in: RoundedRectangle(cornerRadius: 19, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(divider.opacity(0.32), lineWidth: 0.65)
                    .allowsHitTesting(false)
            }
            .shadow(color: bronze.opacity(0.045), radius: 13, y: 5)
        }
    }

    private func mainGoalRow(_ option: ATHLTHPlanGoalOption) -> some View {
        let isSelected = option.id == selectedChoice
        return Button {
            onChooseGoal(option)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: option.icon)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(bronze)
                    .frame(width: 39, height: 39)
                    .background(
                        ATHLTHTrainDesign.paleGold.opacity(0.34),
                        in: Circle()
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(option.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ink)
                        .multilineTextAlignment(.leading)
                    Text(option.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .strokeBorder(
                            isSelected ? bronze : divider.opacity(0.70),
                            lineWidth: isSelected ? 1.6 : 1.25
                        )
                        .frame(width: 21, height: 21)
                    if isSelected {
                        Circle()
                            .fill(bronze)
                            .frame(width: 13, height: 13)
                    }
                }
                .frame(width: 29, height: 40)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 51)
            .padding(.horizontal, 13)
            .padding(.vertical, 1)
            .background(isSelected ? ATHLTHPlanDesign.selectedSurface : Color.clear,
                        in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.title + ". " + option.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Select as your main goal.",
            norwegian: "Velg som hovedmål."
        ))
    }
}

