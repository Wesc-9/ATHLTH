import SwiftUI

/// The start UI has one vocabulary for running, walking and strength.
/// These choices only determine what gets selected in the existing launch
/// coordinator; they never create a second workout or recording engine.
enum ATHLTHQuickStartActivity: Hashable, Identifiable {
    case running, walking, strength
    var id: Self { self }

    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        }
    }

    var symbol: String {
        switch self {
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .strength: return "dumbbell"
        }
    }

    var types: [ATHLTHQuickStartType] {
        switch self {
        case .running: return [.free, .route, .workout, .exercises]
        case .walking: return [.free, .route, .exercises]
        case .strength: return [.free, .workout, .exercises]
        }
    }

    var simpleContentTypes: [ATHLTHQuickStartType] {
        types.filter { $0 != .free }
    }

    func activeSimpleTools(
        configured: Set<ATHLTHQuickStartTool>,
        registeredIPad: Bool,
        showOnIPad: Bool
    ) -> [ATHLTHQuickStartTool] {
        availableTools(registeredIPad: registeredIPad).filter { tool in
            tool == .iPad ? showOnIPad : configured.contains(tool)
        }
    }

    func availableTools(registeredIPad: Bool) -> [ATHLTHQuickStartTool] {
        ATHLTHQuickStartTool.allCases.filter {
            if $0 == .companion && self == .strength { return false }
            if $0 == .iPad { return registeredIPad }
            return true
        }
    }
}

enum ATHLTHQuickStartType: String, Identifiable {
    case free, route, workout, exercises, competition
    var id: String { rawValue }

    func title(for activity: ATHLTHQuickStartActivity) -> String {
        switch self {
        case .free:
            switch activity {
            case .running: return ATHLTHLocalization.choose(
                english: "Free running", norwegian: "Fri løping")
            case .walking: return ATHLTHLocalization.choose(
                english: "Free walking", norwegian: "Fri gåing")
            case .strength: return ATHLTHLocalization.choose(
                english: "Free strength", norwegian: "Fri styrkeøkt")
            }
        case .route: return ATHLTHLocalization.choose(
            english: "Route", norwegian: "Rute")
        case .workout: return ATHLTHLocalization.choose(
            english: "Training workout", norwegian: "Treningsøkt")
        case .exercises:
            switch activity {
            case .running: return ATHLTHLocalization.choose(english: "Running exercises", norwegian: "Løpeøvelser")
            case .walking: return ATHLTHLocalization.choose(english: "Walking exercises", norwegian: "Gåøvelser")
            case .strength: return ATHLTHLocalization.choose(english: "Add exercises", norwegian: "Legg til øvelser")
            }
        case .competition: return ATHLTHLocalization.choose(
            english: "Competition", norwegian: "Konkurranse")
        }
    }

    func subtitle(for activity: ATHLTHQuickStartActivity) -> String {
        switch self {
        case .free: return ATHLTHLocalization.choose(
            english: "Start now, without a plan.",
            norwegian: "Start direkte uten en plan.")
        case .route: return ATHLTHLocalization.choose(
            english: "Follow a saved route.",
            norwegian: "Følg en lagret rute.")
        case .workout: return ATHLTHLocalization.choose(
            english: "Use a workout from your library.",
            norwegian: "Velg en økt fra biblioteket.")
        case .exercises: return activity == .running
            ? ATHLTHLocalization.choose(english: "Choose intervals or other running exercises from the library.", norwegian: "Velg intervaller eller andre løpeøvelser fra biblioteket.")
            : ATHLTHLocalization.choose(english: "Choose exercises before starting.", norwegian: "Velg øvelser før start.")
        case .competition: return ATHLTHLocalization.choose(
            english: "Duel, league or cup against other athletes.",
            norwegian: "Duell, liga eller cup mot andre utøvere.")
        }
    }

    var symbol: String {
        switch self {
        case .free: return "play.circle"
        case .route: return "point.topleft.down.to.point.bottomright.curvepath"
        case .workout: return "list.bullet.clipboard"
        case .exercises: return "plus.circle"
        case .competition: return "trophy"
        }
    }
}

/// Compatibility entry point for callers opening the workout builder.
struct ATHLTHQuickStartSetupModeButton: View {
    let advanced: Bool
    let action: () -> Void

    var body: some View {
        ATHLTHPlannerModeSwitch(advanced: Binding(
            get: { advanced },
            set: { next in if next != advanced { action() } }
        ))
        .accessibilityIdentifier("athlth-quick-setup-mode")
    }
}

/// Advanced retains its existing type list. Simple training starts free and
/// exposes optional content through compact actions, not a second type list.
struct ATHLTHQuickStartTypeSelector: View {
    let activity: ATHLTHQuickStartActivity
    let advanced: Bool
    @Binding var selection: ATHLTHQuickStartType
    var routeAllowed = true
    let onChoose: (ATHLTHQuickStartType) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var confirmFreeReset = false

    private var types: [ATHLTHQuickStartType] { activity.types }

    var body: some View {
        if advanced {
            advancedTypeList
        } else {
            simpleContentActions
        }
    }

    private var simpleContentActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ATHLTHLocalization.choose(
                english: "Make it yours", norwegian: "Gjør økten til din"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(activity.simpleContentTypes.filter { $0 != .route || routeAllowed }) { type in
                Button {
                    selection = type
                    onChoose(type)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: type.symbol)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 29, height: 29)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 8))
                        Text(type.title(for: activity))
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 46)
                    .athlthTrainPaper()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-quick-type-\(type.rawValue)")
            }
            if selection != .free {
                Button(role: .destructive) {
                    confirmFreeReset = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Return to free training", norwegian: "Tilbake til fri trening"),
                          systemImage: "arrow.uturn.backward")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("athlth-quick-type-free")
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Return to free training?", norwegian: "Gå tilbake til fri trening?"),
            isPresented: $confirmFreeReset, titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Remove workout content", norwegian: "Fjern øktinnhold"),
                   role: .destructive) {
                selection = .free
                onChoose(.free)
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "This removes the selected route, goal or exercises from this draft, not from your library.",
                norwegian: "Dette fjerner valgt rute, mål eller øvelser fra dette utkastet, ikke fra biblioteket."))
        }
    }

    private var advancedTypeList: some View {
        VStack(alignment: .leading, spacing: advanced ? 10 : 8) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "Workout type", norwegian: "Velg type"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                if advanced {
                    Text(ATHLTHLocalization.choose(
                        english: "Choose one", norwegian: "Velg én"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            ForEach(types) { type in
                let unavailable = type == .route && !routeAllowed
                Button {
                    guard !unavailable else { return }
                    selection = type
                    onChoose(type)
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: type.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: advanced ? 43 : 32,
                                   height: advanced ? 43 : 32)
                            .background(
                                ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(type.title(for: activity))
                                .font(advanced ? .headline : .subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            if advanced {
                                Text(type.subtitle(for: activity))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer(minLength: 5)
                        Image(systemName: selection == type
                              ? "checkmark.circle.fill" : "chevron.right")
                            .foregroundStyle(selection == type
                                ? ATHLTHPlanDesign.accentInk
                                : ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: advanced ? 70 : 54)
                    .background(
                        selection == type ? ATHLTHPlanDesign.selectedSurface : Color.white,
                        in: RoundedRectangle(cornerRadius: 17))
                    .overlay {
                        RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(
                                ATHLTHPlanDesign.outline,
                                lineWidth: selection == type ? 1.4 : 0.65)
                    }
                    .contentShape(Rectangle())
                }
                .disabled(unavailable)
                .opacity(unavailable ? 0.45 : 1)
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-quick-type-\(type.rawValue)")
            }
        }
    }
}

/// Shared compact choice, with a non-destructive way to reopen the type list.
struct ATHLTHQuickStartChosenTypeRow: View {
    let title: String
    let symbol: String
    let onChange: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 40, height: 40)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
            Text(title).font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer(minLength: 4)
            Button(action: onChange) {
                Label(ATHLTHLocalization.choose(english: "Change type", norwegian: "Bytt type"), systemImage: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .athlthTrainPaper()
    }
}

struct ATHLTHQuickStartBuildButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .padding(12)
            .frame(minHeight: 48)
            .athlthTrainPaper()
        }
        .buttonStyle(.plain)
    }
}

/// Simple training's single introductory card. It is a projection of the
/// selected recipe, not a separate workout or recording model.
struct ATHLTHQuickStartSimpleDetailsCard: View {
    let activity: ATHLTHQuickStartActivity
    let summary: String
    var environment: Binding<RunEnvironment>? = nil
    var plannedContext: PlannedSession? = nil

    var body: some View {
        ATHLTHSimpleWorkoutIdentityCard(
            title: activity.title, summary: summary, symbol: activity.symbol,
            environment: environment, plannedContext: plannedContext)
    }
}

/// One common identity card for all free and configured workout entry flows.
struct ATHLTHSimpleWorkoutIdentityCard: View {
    let title: String
    let summary: String
    let symbol: String
    var environment: Binding<RunEnvironment>? = nil
    var plannedContext: PlannedSession? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ATHLTHLocalization.choose(
                english: "YOUR WORKOUT", norwegian: "DIN TRENINGSØKT"))
                .font(.caption.weight(.semibold))
                .tracking(1)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: symbol)
                    .font(.largeTitle)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
            if let plannedContext {
                Divider()
                Label(ATHLTHLocalization.choose(
                    english: "From your training plan", norwegian: "Fra treningsplanen"),
                    systemImage: "calendar.badge.clock")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                if let minutes = plannedContext.durationMinutes, minutes > 0 {
                    Label("\(minutes) min", systemImage: "clock")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Text(ATHLTHLocalization.choose(
                    english: "iPhone workouts link to this plan after they are saved in Apple Health.",
                    norwegian: "iPhone-økter knyttes til planen når de er lagret i Apple Health."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            if let environment {
                ATHLTHQuickCardioEnvironmentRow(environment: environment, walking: symbol == "figure.walk")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.7)
        }
        .accessibilityIdentifier("athlth-quick-basic-details")
    }
}

enum ATHLTHQuickStartTool: String, CaseIterable, Identifiable {
    case spotify, guidance, equipment, companion, partner, iPad
    var id: String { rawValue }

    var title: String {
        switch self {
        case .spotify: return "Spotify"
        case .guidance: return ATHLTHLocalization.choose(
            english: "Coach & guidance", norwegian: "Coach og veiledning")
        case .equipment: return ATHLTHLocalization.choose(
            english: "Equipment", norwegian: "Utstyr")
        case .companion: return ATHLTHLocalization.choose(
            english: "Walking companion", norwegian: "Turkamerat")
        case .partner: return ATHLTHLocalization.choose(
            english: "Training partner", norwegian: "Treningspartner")
        case .iPad: return ATHLTHLocalization.choose(
            english: "Show on iPad", norwegian: "Vis på iPad")
        }
    }

    var symbol: String {
        switch self {
        case .spotify: return "music.note"
        case .guidance: return "waveform"
        case .equipment: return "backpack"
        case .companion: return "pawprint"
        case .partner: return "person.2"
        case .iPad: return "ipad"
        }
    }
}

/// One expandable tool strip across all Quick Train activities. Advanced
/// exposes the strip immediately; Basic keeps the same choices behind one
/// small button. A disconnected Spotify chip looks inactive but can request
/// an explicit authorization, never silently start playing.
struct ATHLTHQuickStartToolsRow<Detail: View>: View {
    @EnvironmentObject private var spotify: SpotifyPlaybackStore

    let activity: ATHLTHQuickStartActivity
    let advanced: Bool
    @Binding var showOnIPad: Bool
    let iPadAvailable: Bool
    var activeTools: Set<ATHLTHQuickStartTool> = []
    let detail: (ATHLTHQuickStartTool) -> Detail

    @State private var selected: ATHLTHQuickStartTool?
    @State private var basicExpanded = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var confirmSpotifyConnect = false

    private var available: [ATHLTHQuickStartTool] {
        activity.availableTools(registeredIPad: iPadAvailable)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if !advanced {
                simpleActiveTools
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        basicExpanded.toggle()
                        if !basicExpanded { selected = nil }
                    }
                } label: {
                    HStack {
                        Image(systemName: "plus.circle")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(ATHLTHLocalization.choose(
                            english: "Add feature", norwegian: "Legg til funksjon"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Spacer()
                        Image(systemName: basicExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.bold())
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(15)
                    .background(.white, in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-quick-more-settings")
            }

            if !advanced && basicExpanded {
                simpleFeatureGrid
            }

            if advanced {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(available) { tool in
                            Button {
                                switch tool {
                                case .iPad:
                                    showOnIPad.toggle()
                                case .spotify where !spotify.isConnected:
                                    confirmSpotifyConnect = true
                                default:
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        selected = selected == tool ? nil : tool
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: tool.symbol)
                                    Text(tool.title)
                                        .lineLimit(1)
                                    if tool == .iPad, showOnIPad {
                                        Image(systemName: "checkmark.circle.fill")
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(
                                    tool == .spotify && !spotify.isConnected
                                        ? ATHLTHPlanDesign.secondaryInk
                                        : selected == tool || (tool == .iPad && showOnIPad)
                                            ? Color.white : ATHLTHPlanDesign.ink
                                )
                                .padding(.horizontal, 12)
                                .frame(height: 41)
                                .background(
                                    selected == tool || (tool == .iPad && showOnIPad)
                                        ? ATHLTHPlanDesign.accentInk :
                                        tool == .spotify && !spotify.isConnected
                                            ? Color.gray.opacity(0.12)
                                            : ATHLTHPlanDesign.selectedSurface,
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("athlth-quick-tool-\(tool.rawValue)")
                            .accessibilityAddTraits(
                                selected == tool || (tool == .iPad && showOnIPad)
                                    ? .isSelected : []
                            )
                        }
                    }
                    .padding(.horizontal, 1)
                }

            }
            if let selected, selected != .iPad, available.contains(selected) {
                VStack(alignment: .leading, spacing: 10) {
                    detail(selected)
                }
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 17))
                .overlay {
                    RoundedRectangle(cornerRadius: 17)
                        .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.7)
                }
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Connect Spotify?",
                norwegian: "Vil du koble til Spotify?"),
            isPresented: $confirmSpotifyConnect,
            titleVisibility: .visible
        ) {
            if spotify.isConfigured {
                Button(ATHLTHLocalization.choose(
                    english: "Connect Spotify", norwegian: "Koble til Spotify")) {
                    spotify.connect()
                }
            }
            Button(ATHLTHLocalization.choose(
                english: "Not now", norwegian: "Ikke nå"), role: .cancel) {}
        } message: {
            Text(spotify.isConfigured
                 ? ATHLTHLocalization.choose(
                    english: "Connect your Spotify account to select a playlist.",
                    norwegian: "Koble til Spotify-kontoen for å velge spilleliste.")
                 : ATHLTHLocalization.choose(
                    english: "Spotify is not configured in this build.",
                    norwegian: "Spotify er ikke konfigurert i denne versjonen."))
        }
    }

    private func isActive(_ tool: ATHLTHQuickStartTool) -> Bool {
        tool == .iPad ? showOnIPad : activeTools.contains(tool)
    }

    @ViewBuilder
    private var simpleActiveTools: some View {
        let active = activity.activeSimpleTools(
            configured: activeTools, registeredIPad: iPadAvailable,
            showOnIPad: showOnIPad)
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(
                    english: "Active features", norwegian: "Aktive funksjoner"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 240 : 140), spacing: 8)], spacing: 8) {
                    ForEach(active) { tool in
                        simpleToolButton(tool, active: true)
                    }
                }
            }
        }
    }

    private var simpleFeatureGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 240 : 140), spacing: 8)], spacing: 8) {
            ForEach(available.filter { !isActive($0) }) { tool in
                simpleToolButton(tool, active: false)
            }
        }
    }

    private func simpleToolButton(_ tool: ATHLTHQuickStartTool, active: Bool) -> some View {
        Button {
            switch tool {
            case .iPad:
                showOnIPad.toggle()
            case .spotify where !spotify.isConnected:
                confirmSpotifyConnect = true
            default:
                selected = selected == tool ? nil : tool
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tool.symbol)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
                Text(tool.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: active ? "checkmark.circle.fill" : "plus")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
            .padding(10)
            .frame(minHeight: 48)
            .background(active ? ATHLTHPlanDesign.selectedSurface : .white,
                        in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(ATHLTHPlanDesign.outline,
                                  lineWidth: selected == tool ? 1.4 : 0.7)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-quick-tool-\(tool.rawValue)")
        .accessibilityValue(active
            ? ATHLTHLocalization.choose(english: "Active", norwegian: "Aktiv")
            : ATHLTHLocalization.choose(english: "Not active", norwegian: "Ikke aktiv"))
        .accessibilityAddTraits(selected == tool ? .isSelected : [])
    }

}


/// Only location is chosen here. A treadmill is selected on an exercise.
struct ATHLTHQuickCardioEnvironmentRow: View {
    @Binding var environment: RunEnvironment
    var walking = false

    var body: some View {
        HStack {
            Label(walking ? ATHLTHLocalization.choose(english: "Environment", norwegian: "Treningsmiljø") : ATHLTHLocalization.choose(english: "Run environment", norwegian: "Løpemiljø"), systemImage: walking ? "figure.walk" : "figure.run")
                .font(.subheadline.weight(.medium))
            Spacer()
            Menu {
                Button {
                    environment = .outdoor
                } label: {
                    Label("Ute", systemImage: environment == .outdoor ? "checkmark" : "figure.walk")
                }.disabled(environment == .treadmill)
                Button {
                    if environment != .treadmill { environment = .indoor }
                } label: {
                    Label("Innendørs", systemImage: environment != .outdoor ? "checkmark" : "building.2")
                }
            } label: {
                Label(environment == .outdoor ? ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Ute") : ATHLTHLocalization.choose(english: "Indoors", norwegian: "Innendørs"), systemImage: environment == .outdoor ? "figure.walk" : "building.2")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
        }
        .padding(.vertical, 8)
    }
}

struct ATHLTHQuickCardioDraft: Identifiable {
    let id = UUID()
    let block: WorkoutTemplateBlock
}

struct ATHLTHQuickCardioExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var block: WorkoutTemplateBlock
    @State private var goal: String
    @State private var minutes: String
    @State private var distance: String
    @State private var speed: String
    @State private var followsTarget: Bool
    @State private var incline: String
    let onSave: (WorkoutTemplateBlock) -> Void

    init(block: WorkoutTemplateBlock, onSave: @escaping (WorkoutTemplateBlock) -> Void) {
        _block = State(initialValue: block)
        _goal = State(initialValue: block.distanceMeters != nil ? "distance" : block.durationSeconds != nil ? "time" : "open")
        _minutes = State(initialValue: block.durationSeconds.map { String(format: "%g", $0 / 60) } ?? "")
        _distance = State(initialValue: block.distanceMeters.map { String(format: "%g", $0 / 1000) } ?? "")
        _speed = State(initialValue: block.targetPaceSecondsPerKilometer.flatMap { $0 > 0 ? String(format: "%.1f", 3600 / $0) : nil } ?? "")
        _followsTarget = State(initialValue: block.targetPaceSecondsPerKilometer != nil)
        _incline = State(initialValue: block.treadmillInclinePercent.flatMap { $0 == 0 ? nil : String(format: "%g", $0) } ?? "")
        self.onSave = onSave
    }

    private var treadmill: Bool { block.treadmillInclinePercent != nil }
    private func value(_ text: String) -> Double? {
        guard let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")), number.isFinite else { return nil }
        return number
    }
    private var valid: Bool {
        (goal != "time" || value(minutes).map { $0 > 0 && $0 <= 1440 } == true) &&
        (goal != "distance" || value(distance).map { $0 > 0 && $0 <= 500 } == true) &&
        (!treadmill || ((!followsTarget || speed.isEmpty || value(speed).map { (0.1...30).contains($0) } == true) &&
                       (!ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) || value(incline).map { (0.5...20).contains($0) } == true)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(ATHLTHLocalization.choose(english: "Goal", norwegian: "Mål")) {
                    Picker(ATHLTHLocalization.choose(english: "Goal", norwegian: "Mål"), selection: $goal) {
                        Text("Ingenting").tag("open")
                        Text("Tid").tag("time")
                        Text("Distanse").tag("distance")
                    }.pickerStyle(.segmented)
                    if goal == "time" { field(ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"), text: $minutes, unit: "min") }
                    if goal == "distance" { field(ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"), text: $distance, unit: "km") }
                }
                if treadmill {
                    Section("Tredemølle") {
                        Picker("Måltempo", selection: $followsTarget) {
                            Text("Uten mål").tag(false)
                            Text("Følg måltempo").tag(true)
                        }.pickerStyle(.segmented)
                        if followsTarget {
                            field(ATHLTHLocalization.choose(english: "Speed", norwegian: "Fart"), text: $speed, unit: ATHLTHLocalization.choose(english: "km/h", norwegian: "km/t"))
                        }
                        if ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) {
                            field(ATHLTHLocalization.choose(english: "Incline", norwegian: "Stigning"), text: $incline, unit: "%")
                        }
                    }
                }
            }
            .navigationTitle(block.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bruk øvelse") {
                        var copy = block
                        copy.durationSeconds = goal == "time" ? value(minutes).map { $0 * 60 } : nil
                        copy.distanceMeters = goal == "distance" ? value(distance).map { $0 * 1000 } : nil
                        if treadmill {
                            copy.targetPaceSecondsPerKilometer = followsTarget ? value(speed).map { 3600 / $0 } : nil
                            copy.targetPaceMaxSecondsPerKilometer = nil
                            copy.treadmillInclinePercent = ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) ? (value(incline) ?? 0.5) : 0
                            copy.isIndoor = true
                        }
                        onSave(copy)
                        dismiss()
                    }.disabled(!valid)
                }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(" ", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}

struct ATHLTHQuickCardioChoice: View {
    let walking: Bool
    let onChoose: (ATHLTHCardioChoice) -> Void
    var body: some View {
        Menu {
            ForEach(ATHLTHCardioChoice.allCases) { choice in
                Button { onChoose(choice) } label: {
                    Label(choice.title(walking: walking), systemImage: choice.symbol(walking: walking))
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: walking ? "figure.walk" : "figure.run")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 29, height: 29)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 8))
                Text(walking ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå") : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 11)
            .frame(minHeight: 46)
            .athlthTrainPaper()
        }
    }
}
