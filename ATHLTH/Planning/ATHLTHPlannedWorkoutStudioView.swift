import SwiftUI
import Observation

/// A single reference and dispatcher replaces the large tuple of closures in
/// the workout editor. Each SwiftUI render captures its current bindings once;
/// no long-lived model, duplicated draft or workout state is introduced.
/// An unclassified workout (including Train Together) is a mixed workout
/// editor, not a restricted running editor. Classification follows its recipe.
enum ATHLTHStudioContentPolicy {
    static func usesActivityActions(_ activity: ATHLTHPlannedWorkoutType?) -> Bool {
        activity == nil || activity == .running || activity == .walking || activity == .strength
    }

    static func allowsMixedPlannedContent(planned: Bool, activity: ATHLTHPlannedWorkoutType?) -> Bool {
        planned && (activity == nil || activity == .running || activity == .walking)
    }
}

enum ATHLTHWorkoutFormatCatalogue {
    static func kinds(allowsStrength: Bool) -> [WorkoutBlockGroupKind] {
        let available: [WorkoutBlockGroupKind] = allowsStrength
            ? [.intervals, .superset, .circuit, .emom, .amrap, .dropSet] : [.intervals]
        return available.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    static func action(_ kind: WorkoutBlockGroupKind, phase: WorkoutPhaseKind) -> ATHLTHPlannedStudioAction {
        .chooseFormat(phase, kind)
    }
}

struct ATHLTHWorkoutFormatHeader: View {
    @State private var showingInfo = false
    var body: some View {
        HStack(spacing: 6) {
            Text("Format").font(.headline)
            Button { showingInfo = true } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 28, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "About formats", norwegian: "Om format"))
        }
        .alert(ATHLTHLocalization.choose(english: "Workout format", norwegian: "Format"), isPresented: $showingInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Choose a way to structure the workout. Set intervals or select exercises for the chosen group. Presets remain in the exercise library.",
                norwegian: "Velg hvordan økten skal bygges opp. Still inn intervaller eller velg øvelser til formatet. Intervallmaler finner du i øvelsesbiblioteket."))
        }
    }
}

/// A single artwork identity for each training format, shared by the
/// format picker, editable canvas and library / plan previews.
struct ATHLTHWorkoutFormatArtwork: View {
    let kind: WorkoutBlockGroupKind
    var size: CGFloat = 42

    private var assetName: String {
        switch kind {
        case .intervals: return "FormatIntervals"
        case .circuit: return "FormatCircuit"
        case .superset: return "FormatSuperset"
        case .emom: return "FormatEMOM"
        case .amrap: return "FormatAMRAP"
        case .dropSet: return "FormatDropSet"
        }
    }

    var body: some View {
        Image(assetName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
            .accessibilityHidden(true)
    }
}

struct ATHLTHWorkoutFormatRow: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let kind: WorkoutBlockGroupKind
    let action: () -> Void
    private var gold: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }
    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    private var detail: String {
        switch kind {
        case .intervals: return tr("Alternate effort and recovery.", "Veksle mellom drag og pauser.")
        case .superset: return tr("Two or more exercises without rest between them.", "To eller flere øvelser uten pause mellom.")
        case .circuit: return tr("Repeat stations with little or no rest.", "Flere øvelser i runder med korte eller ingen pauser.")
        case .emom: return tr("Start each minute; rest for the remaining time.", "Start hvert minutt; hvil resten av minuttet.")
        case .amrap: return tr("As many rounds or reps as possible in a set time.", "Flest mulig runder eller repetisjoner på gitt tid.")
        case .dropSet: return tr("Lower the weight and continue with minimal rest.", "Reduser vekten og fortsett med minimal pause.")
        }
    }
    private var tags: [(String, String)] {
        switch kind {
        case .intervals: return [("bolt", tr("Endurance", "Kondisjon")), ("clock", tr("Effort + rest", "Drag + pause"))]
        case .superset: return [("dumbbell", tr("Strength", "Styrke")), ("clock", tr("Time saving", "Tidsbesparende"))]
        case .circuit: return [("heart", tr("Fitness & strength", "Kondisjon og styrke")), ("repeat", tr("Full body", "Helkropp"))]
        case .emom: return [("target", tr("Strength & fitness", "Styrke og kondisjon")), ("clock", "1 min")]
        case .amrap: return [("bolt", tr("Work capacity", "Arbeidskapasitet")), ("timer", tr("Timed", "Tidsstyrt"))]
        case .dropSet: return [("dumbbell", tr("Muscle growth", "Muskelvekst")), ("arrow.down.right", tr("Lower load", "Lavere vekt"))]
        }
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ATHLTHWorkoutFormatArtwork(kind: kind, size: 46)
                Rectangle().fill(gold.opacity(0.45)).frame(width: 1, height: 42).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) { tagLabels }
                        VStack(alignment: .leading, spacing: 4) { tagLabels }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "plus").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(gold).frame(minWidth: 22).accessibilityHidden(true)
            }
            .padding(12).frame(minHeight: 82)
            .background(advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 17))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-format-" + kind.rawValue)
    }
    private var tagLabels: some View {
        ForEach(tags.indices, id: \.self) { index in
            Label(tags[index].1, systemImage: tags[index].0)
                .font(.caption2.weight(.medium)).foregroundStyle(gold)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55), in: Capsule())
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

enum ATHLTHPlannedStudioAction {
    case chooseFormat(WorkoutPhaseKind, WorkoutBlockGroupKind)
    case addRun(WorkoutPhaseKind)
    case addWalk(WorkoutPhaseKind)
    case addIntervals(WorkoutPhaseKind)
    case addRunningPreset(WorkoutPhaseKind, ATHLTHRunningExercisePreset)
    case addExercise(WorkoutPhaseKind)
    case dropLibraryExercise(UUID, WorkoutPhaseKind, UUID?)
    case nativeMove(UUID, WorkoutPhaseKind, UUID?)
    case addFreeStrength(WorkoutPhaseKind)
    case addSuperset(WorkoutPhaseKind)
    case addCircuit(WorkoutPhaseKind)
    case addStrengthMode(WorkoutPhaseKind, WorkoutBlockGroupKind)
    case setGroupClock(UUID, TimeInterval)
    case setStationTransition(UUID, Int)
    case addDropStage(UUID)
    case addExerciseToSuperset(WorkoutPhaseKind, UUID)
    case addRestToSuperset(WorkoutPhaseKind, UUID)
    case moveSupersetMember(UUID, UUID)
    case setSupersetRounds(UUID, Int)
    case ungroupSuperset(UUID)
    case deleteSuperset(UUID)
    case addRest(WorkoutPhaseKind)
    case addActiveRest(WorkoutPhaseKind)
    case addWorkout(WorkoutPhaseKind)
    case chooseLibraryWorkout
    case selectRoute(WorkoutPhaseKind)
    case buildRoute(WorkoutPhaseKind)
    case addOther(WorkoutPhaseKind)
    case edit(UUID)
    case quickEdit(UUID)
    case exerciseInfo(UUID)
    case replaceExercise(UUID)
    case inspectInterval(UUID, Bool)
    case move(UUID, WorkoutPhaseKind, UUID?)
    case extractStation(UUID, WorkoutPhaseKind, UUID?)
    case duplicate(UUID)
    case remove(UUID)
    case removePhase(WorkoutPhaseKind)
    case updateIntervalGroup(UUID, Int, Bool)
    case adjustInterval(UUID, [WorkoutTemplateBlock])
    case copyIntervalTargets(UUID)
    case ungroupIntervals(UUID)
    case deleteInterval(UUID)
}

@MainActor
final class ATHLTHPlannedStudioActions {
    let canDropLibraryExercise: Bool
    let canMoveNativeBlock: Bool
    let canInspectInterval: Bool
    private let dispatch: (ATHLTHPlannedStudioAction) -> Bool

    init(canDropLibraryExercise: Bool, canMoveNativeBlock: Bool,
         canInspectInterval: Bool, dispatch: @escaping (ATHLTHPlannedStudioAction) -> Bool) {
        self.canDropLibraryExercise = canDropLibraryExercise
        self.canMoveNativeBlock = canMoveNativeBlock
        self.canInspectInterval = canInspectInterval
        self.dispatch = dispatch
    }

    @discardableResult
    func perform(_ action: ATHLTHPlannedStudioAction) -> Bool {
        switch action {
        case .dropLibraryExercise where !canDropLibraryExercise,
             .nativeMove where !canMoveNativeBlock,
             .inspectInterval where !canInspectInterval:
            return false
        default:
            return dispatch(action)
        }
    }
}


/// Geometry used only by live reordering. A reference buffer avoids
/// invalidating the entire SwiftUI workout editor every time scrolling
/// changes the onscreen position of one of dozens of exercise rows.
/// Finger/drag state remains SwiftUI @State so active drags still animate.
private final class ATHLTHStudioScrollFrameCache {
    var rowFrames: [UUID: CGRect] = [:]
    var phaseFrames: [WorkoutPhaseKind: CGRect] = [:]
}

/// The floating preview is the only view that observes per-frame finger motion.
@Observable private final class ATHLTHStudioDragMotion {
    var center: CGPoint = .zero
}

private struct ATHLTHStudioDragPosition: ViewModifier {
    let motion: ATHLTHStudioDragMotion
    func body(content: Content) -> some View {
        content.position(motion.center)
    }
}

/// The single Plan-specific presentation for the unified workout recipe.
/// No parallel workout model: every row is a real editable WorkoutTemplateBlock.
/// Phases are optional; an empty scratch workout has no preset sections.
struct ATHLTHPlannedWorkoutStudioView: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Binding var blocks: [WorkoutTemplateBlock]
    @Binding var visiblePhases: Set<WorkoutPhaseKind>
    @Binding var selectedPhase: WorkoutPhaseKind

    let advanced: Bool
    let activity: ATHLTHPlannedWorkoutType?
    let hasSelectedRoute: Bool
    let actions: ATHLTHPlannedStudioActions
    var allowsStrengthForms: Bool = false
    private func onAddRun(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addRun(phase))
    }
    private func onAddWalk(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addWalk(phase))
    }
    private func onAddIntervals(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addIntervals(phase))
    }
    private func onAddRunningPreset(_ phase: WorkoutPhaseKind, _ preset: ATHLTHRunningExercisePreset) {
        _ = actions.perform(.addRunningPreset(phase, preset))
    }
    private func onAddExercise(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addExercise(phase))
    }
    private var onDropLibraryExercise: ((UUID, WorkoutPhaseKind, UUID?) -> Bool)? {
        guard actions.canDropLibraryExercise else { return nil }
        return { [actions] id, phase, target in actions.perform(.dropLibraryExercise(id, phase, target)) }
    }
    var showsEmbeddedDragLibrary = true
    private var onNativeMove: ((UUID, WorkoutPhaseKind, UUID?) -> Bool)? {
        guard actions.canMoveNativeBlock else { return nil }
        return { [actions] id, phase, target in actions.perform(.nativeMove(id, phase, target)) }
    }
    @State private var nativeDragEditorID = UUID()
    @State private var libraryDropPhase: WorkoutPhaseKind?
    private func onAddFreeStrength(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addFreeStrength(phase))
    }
    private func onAddSuperset(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addSuperset(phase))
    }
    private func onAddCircuit(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addCircuit(phase))
    }
    private func onAddStrengthMode(_ phase: WorkoutPhaseKind, _ kind: WorkoutBlockGroupKind) {
        _ = actions.perform(.addStrengthMode(phase, kind))
    }
    private func onSetGroupClock(_ id: UUID, _ seconds: TimeInterval) {
        _ = actions.perform(.setGroupClock(id, seconds))
    }
    private func onSetStationTransition(_ id: UUID, _ seconds: Int) {
        _ = actions.perform(.setStationTransition(id, seconds))
    }
    private func onAddDropStage(_ id: UUID) {
        _ = actions.perform(.addDropStage(id))
    }
    private func onAddExerciseToSuperset(_ phase: WorkoutPhaseKind, _ id: UUID) {
        _ = actions.perform(.addExerciseToSuperset(phase, id))
    }
    private func onAddRestToSuperset(_ phase: WorkoutPhaseKind, _ id: UUID) {
        _ = actions.perform(.addRestToSuperset(phase, id))
    }
    private func onMoveSupersetMember(_ id: UUID, _ targetID: UUID) {
        _ = actions.perform(.moveSupersetMember(id, targetID))
    }
    private func onSetSupersetRounds(_ id: UUID, _ rounds: Int) {
        _ = actions.perform(.setSupersetRounds(id, rounds))
    }
    private func onUngroupSuperset(_ id: UUID) {
        _ = actions.perform(.ungroupSuperset(id))
    }
    private func onDeleteSuperset(_ id: UUID) {
        _ = actions.perform(.deleteSuperset(id))
    }
    private func onAddRest(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addRest(phase))
    }
    private func onAddActiveRest(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addActiveRest(phase))
    }
    private func onAddWorkout(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addWorkout(phase))
    }
    private func onChooseLibraryWorkout() {
        _ = actions.perform(.chooseLibraryWorkout)
    }
    private func onSelectRoute(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.selectRoute(phase))
    }
    private func onBuildRoute(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.buildRoute(phase))
    }
    private func onAddOther(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.addOther(phase))
    }
    private func onEdit(_ id: UUID) {
        _ = actions.perform(.edit(id))
    }
    var inlineSelectedID: UUID? = nil
    private func onMove(_ id: UUID, _ phase: WorkoutPhaseKind, _ targetID: UUID?) {
        _ = actions.perform(.move(id, phase, targetID))
    }
    private func onDuplicate(_ id: UUID) {
        _ = actions.perform(.duplicate(id))
    }
    private func onRemove(_ id: UUID) {
        _ = actions.perform(.remove(id))
    }
    private func onRemovePhase(_ phase: WorkoutPhaseKind) {
        _ = actions.perform(.removePhase(phase))
    }
    private func onAdjustInterval(_ id: UUID, _ replacement: [WorkoutTemplateBlock]) {
        _ = actions.perform(.adjustInterval(id, replacement))
    }
    private func onCopyIntervalTargets(_ id: UUID) {
        _ = actions.perform(.copyIntervalTargets(id))
    }
    private func onUngroupIntervals(_ id: UUID) {
        _ = actions.perform(.ungroupIntervals(id))
    }
    private func onDeleteInterval(_ id: UUID) {
        _ = actions.perform(.deleteInterval(id))
    }

    @State private var phasePendingDeletion: WorkoutPhaseKind?
    @State private var phaseProjectionMemo = ATHLTHBoundedProjectionMemo<
        ATHLTHStudioPhaseRenderRows.ProjectionKey, ATHLTHStudioPhaseRenderRows.Projection
    >(capacity: 4)
    @State private var intervalDetails: IntervalSelection?
    @State private var intervalStepAfterDismiss: UUID?
    @State private var intervalToAdjust: IntervalSelection?
    @State private var strengthFormatToAdjust: IntervalSelection?
    @State private var intervalPendingDeletion: UUID?
    @State private var draggingID: UUID?
    @State private var dragDestination: ReorderDestination?
    @Environment(\.scenePhase) private var scenePhase

    private enum ReorderDestination: Equatable {
        case step(WorkoutPhaseKind, UUID?)
        case member(UUID)
        case extractedStation(WorkoutPhaseKind, UUID?)
    }
    @State private var addSheetRequest: AddSheetRequest?
    @State private var queuedAddAction: AddSheetAction?
    @State private var addSubpageOverride: AddPage?

    private enum AddPage { case root, recovery, runningMode, strengthMode, trainingForms }

    /// The entry page belongs to the presented item, not a separate state
    /// write that SwiftUI may not observe on the first sheet presentation.
    private struct AddSheetRequest: Identifiable {
        let id = UUID()
        let phase: WorkoutPhaseKind
        let entryPage: AddPage
    }
    private var usesActivityActions: Bool {
        ATHLTHStudioContentPolicy.usesActivityActions(activity)
    }

    private enum AddSheetAction {
        case format(WorkoutPhaseKind, WorkoutBlockGroupKind)
        case run(WorkoutPhaseKind)
        case walk(WorkoutPhaseKind)
        case exercise(WorkoutPhaseKind)
        case freeStrength(WorkoutPhaseKind)
        case superset(WorkoutPhaseKind)
        case circuit(WorkoutPhaseKind)
        case strengthMode(WorkoutPhaseKind, WorkoutBlockGroupKind)
        case workout(WorkoutPhaseKind)
        case intervals(WorkoutPhaseKind)
        case runningPreset(WorkoutPhaseKind, ATHLTHRunningExercisePreset)
        case rest(WorkoutPhaseKind)
        case activeRest(WorkoutPhaseKind)
        case route(WorkoutPhaseKind)
        case buildRoute(WorkoutPhaseKind)
        case other(WorkoutPhaseKind)
    }

    private struct IntervalSelection: Identifiable {
        let id: UUID
        var showRecovery = false
        var scopedRecovery: Bool? = nil
    }
    @State private var outerCardDrag = ATHLTHLiveCardDrag()
    @GestureState private var outerCardGestureActive = false
    @State private var originalSelectedPhase: WorkoutPhaseKind?
    @State private var dragMotion = ATHLTHStudioDragMotion()
    @State private var dragFingerOffsetY: CGFloat = 0
    @State private var dragGeometry = ATHLTHStudioScrollFrameCache()

    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }
    private var bronze: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }
    private var paper: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface }
    private var workoutGold: Color { ATHLTHTheme.premiumGold }
    private var workoutGoldInk: Color { ATHLTHTheme.planGoldInk }
    private var groupGoldSurface: Color { ATHLTHAdvancedWorkoutPalette.groupSurface }
    private var groupGoldIcon: Color { ATHLTHTheme.planPaleGold }

    private var phases: [WorkoutPhaseKind] {
        ATHLTHWorkoutPhaseDeletionPolicy.orderedVisiblePhases(
            for: blocks, visiblePhases: visiblePhases
        )
    }

    private func presentationPhase(for block: WorkoutTemplateBlock) -> WorkoutPhaseKind {
        guard let index = blocks.firstIndex(where: {
            $0.editorDragID == block.editorDragID
        }) else {
            return ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(
                for: block, visiblePhases: visiblePhases
            )
        }
        return ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(
            at: index, in: blocks, visiblePhases: visiblePhases
        )
    }

    private var routeAsWholeWorkout: WorkoutTemplateBlock? {
        guard hasSelectedRoute, visiblePhases.isEmpty,
              blocks.count == 1, blocks[0].kind == .run,
              blocks[0].distanceMeters != nil else { return nil }
        return blocks[0]
    }

    private func entries(in phase: WorkoutPhaseKind) -> [WorkoutTemplateBlock] {
        // Reuse source indices; filtering preserves effort/recovery chronology.
        let classified = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
            for: blocks, visiblePhases: visiblePhases
        )
        return zip(blocks, classified).compactMap { pair in
            pair.1 == phase ? pair.0 : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ØKTINNHOLD")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(2)
                        .foregroundStyle(bronze)
                    Text(ATHLTHLocalization.choose(
                        english: "Build your workout", norwegian: "Bygg økten"
                    ))
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
                }
                Spacer(minLength: 2)
                addSectionMenu
            }

            if ATHLTHDeviceRole.isIPad, showsEmbeddedDragLibrary, let onDropLibraryExercise {
                ATHLTHStudioDragExerciseLibrary { id in
                    _ = onDropLibraryExercise(id, selectedPhase, nil)
                }
            }

            if let routeBlock = routeAsWholeWorkout {
                VStack(alignment: .leading, spacing: 9) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Route as complete workout",
                            norwegian: "Rute som hele økten"
                        ), systemImage: "map"
                    )
                    .font(.headline)
                    .foregroundStyle(ink)
                    stepRow(routeBlock, position: 1, phase: .main)
                    addContentMenu(.main)
                }
                .padding(12)
                .athlthPlanCard(radius: 19)
            } else if phases.isEmpty {
                VStack(spacing: 13) {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 25))
                        .foregroundStyle(bronze)
                    Text(ATHLTHLocalization.choose(
                        english: "Start with a blank workout",
                        norwegian: "Start med en tom økt"
                    ))
                    .font(.headline)
                    Text(ATHLTHLocalization.choose(
                        english: "Add an activity, a route, or a workout section. No warm-up or main set is required.",
                        norwegian: "Legg til en øvelse, rute eller øktdel. Oppvarming og hoveddel er valgfrie."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    if usesActivityActions {
                        activityEmptyActions
                    } else {
                    // All three starting points have the same visual
                    // priority. Reuse the existing picker and add callbacks.
                    HStack(spacing: 7) {
                        emptyWorkoutAction(
                            ATHLTHLocalization.choose(
                                english: "Add exercise", norwegian: "Legg til øvelse"
                            ),
                            symbol: "plus",
                            identifier: "athlth-workout-add-exercise"
                        ) {
                            // An exercise action always opens the library.
                            onAddExercise(.main)
                        }
                        emptyWorkoutAction(
                            ATHLTHLocalization.choose(
                                english: "Route", norwegian: "Rute"
                            ),
                            symbol: "point.topleft.down.to.point.bottomright.curvepath",
                            identifier: "athlth-workout-add-route"
                        ) {
                            onSelectRoute(.main)
                        }
                        emptyWorkoutAction(
                            ATHLTHLocalization.choose(
                                english: "Workout", norwegian: "Treningsøkt"
                            ),
                            symbol: "books.vertical",
                            identifier: "athlth-workout-choose-from-library"
                        ) {
                            onChooseLibraryWorkout()
                        }
                    }
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity)
                .athlthPlanCard(radius: 22)
                .dropDestination(for: String.self) { values, _ in
                    receiveLibraryExercise(values, phase: .main)
                }
            }

            if routeAsWholeWorkout == nil {
                if advanced {
                    ForEach(phases) { phase in
                        phaseCard(phase)
                    }
                } else {
                    simpleBuilderOutline
                        .dropDestination(for: String.self) { values, _ in
                            receiveLibraryExercise(values, phase: .main)
                        }
                }
            }

        }
        .animation(.easeInOut(duration: 0.18), value: visiblePhases)
        .coordinateSpace(name: "athlthWorkoutStudio")
        .simultaneousGesture(outerCardReorderGesture, including: advanced ? .all : .none)
        .onChange(of: outerCardGestureActive) { wasActive, isActive in
            if wasActive && !isActive && outerCardDrag.activeID != nil { cancelOuterCardReorder() }
        }
        // A native Menu with thirteen items resets its scroll position when
        // live workout/settings data updates the parent. A persistent sheet
        // owns scrolling independently of those updates and keeps the same
        // underlying add callbacks, with no duplicated workout engine.
        .sheet(item: $addSheetRequest, onDismiss: {
            addSubpageOverride = nil
            performQueuedAddAction()
        }) { request in
            let phase = request.phase
            let addPage = addSubpageOverride ?? request.entryPage
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if addPage == .root {
                            addSheetOptions(for: phase)
                        } else {
                            addSubpage(addPage, for: phase)
                        }
                    }
                    .padding(17)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas).ignoresSafeArea())
                .navigationTitle(ATHLTHLocalization.choose(
                    english: addPage == .trainingForms ? "Format" : addPage == .runningMode ? "Running mode" : addPage == .strengthMode ? "Strength mode" : addPage == .recovery ? "Recovery" : "Add to workout",
                    norwegian: addPage == .trainingForms ? "Format" : addPage == .runningMode ? "Løpemodus" : addPage == .strengthMode ? "Styrkemodus" : addPage == .recovery ? "Pause" : "Legg til i økten"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        if addPage == .trainingForms { ATHLTHWorkoutFormatHeader() }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        if addSubpageOverride != nil && addPage != request.entryPage {
                            Button(ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake")) {
                                if addPage == .runningMode && request.entryPage == .root && !advanced {
                                    addSubpageOverride = .trainingForms
                                } else {
                                    addSubpageOverride = nil
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Close", norwegian: "Lukk"
                        )) {
                            addSheetRequest = nil
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $intervalDetails, onDismiss: {
            guard let id = intervalStepAfterDismiss else { return }
            intervalStepAfterDismiss = nil
            // Present the existing step editor only after the detail sheet
            // has dismissed. Do not stack competing parent sheets.
            Task { @MainActor in
                await Task.yield()
                guard blocks.contains(where: { $0.editorDragID == id }) else { return }
                onEdit(id)
            }
        }) { selection in
            intervalDetailSheet(selection.id)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $intervalToAdjust) { selection in
            ATHLTHIntervalGroupAdjustmentView(
                groupID: selection.id, blocks: blocks,
                initiallyShowRecovery: selection.showRecovery,
                scopedRecovery: selection.scopedRecovery,
                settingsOnly: selection.scopedRecovery == nil
            ) { replacement in
                onAdjustInterval(selection.id, replacement)
            }
        }
        .sheet(item: $strengthFormatToAdjust) { selection in
            strengthFormatDetails(selection.id)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Delete entire interval?",
                norwegian: "Slette hele intervallen?"
            ),
            isPresented: Binding(
                get: { intervalPendingDeletion != nil },
                set: { if !$0 { intervalPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Delete entire interval",
                norwegian: "Slett hele intervallen"
            ), role: .destructive) {
                if let id = intervalPendingDeletion {
                    onDeleteInterval(id)
                }
                intervalPendingDeletion = nil
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {
                intervalPendingDeletion = nil
            }
        } message: {
            let count = blocks.filter { $0.groupID == intervalPendingDeletion }.count
            Text(ATHLTHLocalization.format(
                english: "All %d efforts and recoveries in this interval will be deleted. Other workout sections are kept.",
                norwegian: "Alle %d drag og pauser i intervallen slettes. Resten av treningsøkten beholdes.",
                count
            ))
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Delete workout section?",
                norwegian: "Slette hele kategorien?"
            ),
            isPresented: Binding(
                get: { phasePendingDeletion != nil },
                set: { if !$0 { phasePendingDeletion = nil } }
            )
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Delete section", norwegian: "Slett kategori"
            ), role: .destructive) {
                if let phase = phasePendingDeletion {
                    onRemovePhase(phase)
                }
                phasePendingDeletion = nil
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {
                phasePendingDeletion = nil
            }
        } message: {
            let count = phasePendingDeletion.map { entries(in: $0).count } ?? 0
            Text(ATHLTHLocalization.format(
                english: "All %d workout steps in this section will also be deleted. This cannot be undone.",
                norwegian: "Alle %d deløkter i kategorien slettes også. Dette kan ikke angres.",
                count
            ))
        }
        // Keep the source row mounted until release. Only the lightweight
        // preview follows the finger; the canonical recipe changes once on drop.
        .overlay(alignment: .topLeading) {
            if let draggingID,
               let block = blocks.first(where: { $0.editorDragID == draggingID }),
               let frame = dragGeometry.rowFrames[draggingID] {
                ATHLTHPlannedWorkoutStepRow(
                    block: block,
                    position: (entries(in: presentationPhase(for: block))
                        .firstIndex(where: { $0.editorDragID == draggingID }) ?? 0) + 1,
                    canMoveUp: false,
                    canMoveDown: false,
                    onEdit: {},
                    onDelete: {},
                    onMoveBy: { _ in },
                    onMoveToPhase: { _ in },
                    onReorderMove: { _ in },
                    onReorderEnd: {},
                    allowsStructuralEditing: false,
                    showsPosition: false
                )
                .frame(width: frame.width, height: frame.height)
                .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface),
                            in: RoundedRectangle(cornerRadius: 13))
                .scaleEffect(1.035)
                .shadow(color: .black.opacity(0.19), radius: 12, y: 7)
                .modifier(ATHLTHStudioDragPosition(motion: dragMotion))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .zIndex(100)
            }
        }
        .onDisappear {
            cancelLiveReorder()
            cancelOuterCardReorder()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                cancelLiveReorder()
                cancelOuterCardReorder()
            }
        }
        .onChange(of: advanced) { _, isAdvanced in
            if !isAdvanced { cancelLiveReorder() }
        }
    }

    /// One shared compact presentation of the SAME canonical recipe used by
    /// Quick Train and planned workouts; no separate easy-mode editor model.
    /// Advanced still owns per-step edits, targets, reordering and all groups.
    private var simpleBuilderOutline: some View {
        let outlines = ATHLTHSimpleWorkoutOutline.stages(
            for: blocks.expandedForExecution()
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(ATHLTHLocalization.choose(
                english: "Your workout at a glance",
                norwegian: "Økten din – kort fortalt"
            ))
            .font(.headline)
            .foregroundStyle(ink)

            ForEach(phases) { phase in
                let stageRows = outlines.filter { $0.phase == phase }
                let items = stageRows.flatMap(\.items)
                let plannedSeconds = stageRows.compactMap(\.plannedSeconds)
                    .reduce(0, +)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: phase.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(bronze)
                            .frame(width: 36, height: 36)
                            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface), in: Circle())
                        Text(phase.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ink)
                        Spacer(minLength: 4)
                        if plannedSeconds > 0 {
                            Text(ATHLTHWorkoutDurationEstimator.conciseDuration(
                                plannedSeconds
                            ))
                            .font(.caption)
                            .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk))
                        }
                    }

                    if items.isEmpty {
                        Text(ATHLTHLocalization.choose(
                            english: "Nothing added yet", norwegian: "Ingen deler lagt til"
                        ))
                        .font(.caption)
                        .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk))
                    } else {
                        ForEach(Array(items.prefix(3))) { item in
                            HStack(spacing: 9) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 13))
                                    .foregroundStyle(bronze)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(ink)
                                    if !item.detail.isEmpty {
                                        Text(item.detail)
                                            .font(.caption)
                                            .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk))
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .accessibilityElement(children: .combine)
                        }

                        if items.count > 3 {
                            Text(ATHLTHLocalization.choose(
                                english: "\(items.count - 3) more variations · see Advanced",
                                norwegian: "\(items.count - 3) flere varianter · se Avansert"
                            ))
                            .font(.caption)
                            .foregroundStyle(bronze)
                        }
                    }

                    simplePhaseAddMenu(phase)
                }
                .padding(14)
                .athlthPlanCard(radius: 19)
            }

            if !blocks.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Need different pace, rest, targets or individual steps? Switch to Advanced. Your workout stays the same.",
                    norwegian: "Vil du endre tempo, pauser, mål eller enkeltdrag? Bytt til Avansert. Økten beholdes som den er."
                ))
                .font(.caption)
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk))
                .padding(.horizontal, 5)
            }
        }
        .accessibilityIdentifier("athlth-simple-workout-builder-outline")
    }

    @ViewBuilder
    private func simplePhaseAddMenu(_ phase: WorkoutPhaseKind) -> some View {
        if usesActivityActions {
            addContentMenu(phase)
        } else {
        Menu {
            if activity == .strength {
                Button {
                    onAddExercise(phase)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Exercise", norwegian: "Øvelse"
                    ), systemImage: "dumbbell")
                }
                Button {
                    onAddFreeStrength(phase)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Free strength", norwegian: "Fri styrke"
                    ), systemImage: "figure.strengthtraining.traditional")
                }
            } else {
                Button {
                    onAddRun(phase)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Activity", norwegian: "Aktivitet"
                    ), systemImage: "figure.run")
                }
                if activity == .running || activity == .walking {
                    Button {
                        onAddIntervals(phase)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Intervals", norwegian: "Intervaller"
                        ), systemImage: "timer")
                    }
                }
            }
            Button {
                onAddRest(phase)
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Recovery", norwegian: "Pause"
                ), systemImage: "pause")
            }
        } label: {
            Label(ATHLTHLocalization.choose(
                english: "Add to section", norwegian: "Legg til i øktdelen"
            ), systemImage: "plus")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(bronze)
            .frame(maxWidth: .infinity, minHeight: 43)
            .background(
                (advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface),
                in: RoundedRectangle(cornerRadius: 12)
            )
        }
        }
    }

    /// Compact, equal-priority actions in the empty workout builder.
    /// A shared capsule style prevents the library action from dominating
    /// the exercise and route actions on narrow iPhone displays.
    private func openAddPage(_ page: AddPage, phase: WorkoutPhaseKind) {
        addSubpageOverride = nil
        addSheetRequest = AddSheetRequest(phase: phase, entryPage: page)
    }

    private var activityEmptyActions: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                if activity == .strength {
                    emptyWorkoutAction(ATHLTHLocalization.choose(english: "Free strength", norwegian: "Fri styrke"),
                        symbol: "dumbbell", identifier: "athlth-workout-add-free-strength") { onAddFreeStrength(.main) }
                }
                emptyWorkoutAction(ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"),
                    symbol: "figure.run", identifier: "athlth-workout-add-running") { onAddRun(.main) }
                emptyWorkoutAction(ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå"),
                    symbol: "figure.walk", identifier: "athlth-workout-add-walking") { onAddWalk(.main) }
                if activity == nil && allowsStrengthForms {
                    emptyWorkoutAction(ATHLTHLocalization.choose(english: "Free strength", norwegian: "Fri styrke"),
                        symbol: "dumbbell", identifier: "athlth-workout-add-free-strength") { onAddFreeStrength(.main) }
                } else {
                    emptyWorkoutExerciseAction
                }
                if activity != .strength {
                    emptyWorkoutFormAction
                }
            }
            HStack(spacing: 7) {
                if activity == .strength {
                    emptyWorkoutFormAction
                } else {
                    emptyWorkoutAction(ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"),
                        symbol: "map", identifier: "athlth-workout-add-route") { onSelectRoute(.main) }
                }
                emptyWorkoutAction(ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt"),
                    symbol: "books.vertical", identifier: "athlth-workout-choose-from-library") { onAddWorkout(.main) }
                emptyWorkoutAction(ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
                    symbol: "pause", identifier: "athlth-workout-add-rest") { openAddPage(.recovery, phase: .main) }
            }
            HStack(spacing: 7) {
                if activity == nil && allowsStrengthForms {
                    emptyWorkoutExerciseAction
                }
                emptyWorkoutAction(ATHLTHLocalization.choose(english: "Add other", norwegian: "Legg til annet"),
                    symbol: "square.grid.2x2", identifier: "athlth-workout-add-other") { onAddOther(.main) }
            }
        }
    }

    private var emptyWorkoutExerciseAction: some View {
        emptyWorkoutAction(ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse"),
            symbol: activity == .strength ? "dumbbell" : "plus", identifier: "athlth-workout-add-exercise") { onAddExercise(.main) }
    }

    private var emptyWorkoutFormAction: some View {
        emptyWorkoutAction(ATHLTHLocalization.choose(english: "Format", norwegian: "Format"),
            symbol: "square.stack.3d.up", identifier: activity == .strength ? "athlth-workout-add-strength-mode" : "athlth-workout-add-running-mode") { openAddPage(.trainingForms, phase: .main) }
    }

    private func emptyWorkoutAction(
        _ title: String,
        symbol: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .fixedSize()
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(bronze)
            .frame(maxWidth: .infinity, minHeight: 46)
            .padding(.horizontal, 5)
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var addSectionMenu: some View {
        let existingPhases = Set(phases)
        return Menu {
            ForEach(WorkoutPhaseKind.allCases.filter { $0 != .recovery }) { phase in
                Button {
                    // Existing sections include both explicitly added empty
                    // sections and sections inferred from the workout contents.
                    guard !phases.contains(phase) else { return }
                    visiblePhases.insert(phase)
                    selectedPhase = phase
                } label: {
                    Label(phase.title, systemImage: phase.symbol)
                }
                .disabled(existingPhases.contains(phase))
            }
            // Routes belong in the contents menu of each category, not
            // alongside categories in the outer Add category menu.
        } label: {
            Label(ATHLTHLocalization.choose(
                english: "Add category", norwegian: "Legg til kategori"
            ), systemImage: "plus.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.onPremiumAccent)
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(ATHLTHTheme.premiumGold, in: Capsule())
        }
    }

    private func receiveLibraryExercise(_ values: [String], phase: WorkoutPhaseKind, before target: UUID? = nil) -> Bool {
        guard let payload = ATHLTHStudioDragPayload.decode(values) else { return false }
        let accepted: Bool
        switch payload {
        case .exercise(let id):
            guard ATHLTHDeviceRole.isIPad else { return false }
            accepted = onDropLibraryExercise?(id, phase, target) ?? false
        case .block:
            guard let id = payload.localBlockID(in: nativeDragEditorID) else { return false }
            accepted = onNativeMove?(id, phase, target) ?? false
        }
        if accepted {
            selectedPhase = phase
        }
        return accepted
    }

    private func nativeDragRow<Content: View>(
        id: UUID, phase: WorkoutPhaseKind, isFormat: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .modifier(ATHLTHStudioRowDropTarget { values in
                // Native drag is still used for copying exercises from the
                // iPad library, never for a local workout card move.
                receiveLibraryExercise(values, phase: phase, before: id)
            })
            .modifier(ATHLTHLiveCardDragModifier(drag: outerCardDrag, id: id,
                coordinateSpace: "athlthWorkoutStudio"))
    }

    private var outerReorderRows: [ATHLTHLiveCardDrag.Row] {
        var seen = Set<UUID>()
        let presented = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(for: blocks, visiblePhases: visiblePhases)
        return blocks.enumerated().compactMap { index, block in
            let group = block.groupID ?? block.editorDragID
            guard seen.insert(group).inserted, outerCardDrag.frames[block.editorDragID] != nil else { return nil }
            return .init(id: block.editorDragID, phase: presented[index])
        }
    }

    private var outerCardReorderGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.22, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0,
                                          coordinateSpace: .named("athlthWorkoutStudio")))
            .updating($outerCardGestureActive) { value, active, _ in
                if case .second(true, _) = value { active = true }
            }
            .onChanged { value in
                if case .second(true, let movement?) = value { updateOuterCardReorder(movement) }
            }
            .onEnded { value in
                if case .second(true, _) = value { finishOuterCardReorder() }
                else { cancelOuterCardReorder() }
            }
    }

    private func updateOuterCardReorder(_ movement: DragGesture.Value) {
        guard draggingID == nil else { return }
        let rows = outerReorderRows
        if outerCardDrag.activeID == nil {
            guard outerCardDrag.begin(at: movement.startLocation, rows: rows,
                blocks: blocks, phases: visiblePhases, gripWidth: 28, gripHeight: 58) else { return }
            originalSelectedPhase = selectedPhase
        }
        guard let id = outerCardDrag.activeID else { return }
        let direction = outerCardDrag.track(movement.location)
        guard let destination = outerCardDrag.destination(rows: rows, direction: direction,
            point: movement.location, emptyPhaseOnly: true) else { return }
        let phase: WorkoutPhaseKind
        let target: UUID?
        switch destination {
        case .row(let row): phase = row.phase; target = row.id
        case .phase(let value): phase = value; target = nil
        }
        let moved = ATHLTHStudioBlockReorder.moving(id, to: phase, over: target, in: blocks)
        guard moved != blocks || moved.map(\.editorDragID) != blocks.map(\.editorDragID) else { return }
        withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.88)) {
            if let source = rows.first(where: { $0.id == id }) { visiblePhases.insert(source.phase) }
            visiblePhases.insert(phase)
            selectedPhase = phase
            blocks = moved
        }
    }

    private func finishOuterCardReorder() {
        guard outerCardDrag.activeID != nil else { return }
        withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.9)) {
            outerCardDrag.reset()
            originalSelectedPhase = nil
        }
    }

    private func cancelOuterCardReorder() {
        guard outerCardDrag.activeID != nil else { return }
        let original = outerCardDrag.originalBlocks
        let originalPhases = outerCardDrag.originalPhases
        withAnimation(.easeOut(duration: 0.16)) {
            outerCardDrag.reset()
            blocks = original
            visiblePhases = originalPhases
            if let originalSelectedPhase { selectedPhase = originalSelectedPhase }
            originalSelectedPhase = nil
        }
    }

    /// Same grip and neutral surface as ordinary exercise rows.
    /// The host gesture lifts the entire group from its header grip.
    private func formatHeader<Content: View>(
        first: WorkoutTemplateBlock?, phase: WorkoutPhaseKind,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 4) {
            if first != nil {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ink.opacity(0.31))
                    .frame(width: 21, height: 58)
                    .contentShape(Rectangle())
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Drag entire workout group", norwegian: "Dra hele treningsgruppen"))
            } else {
                Color.clear.frame(width: 21, height: 58)
            }
            HStack(spacing: 8) {
                content()
            }
            .padding(.leading, 9)
            .padding(.trailing, 4)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas,
                        in: RoundedRectangle(cornerRadius: 15))
        }
        .modifier(ATHLTHStudioRowDropTarget { values in
            guard let first else { return false }
            return receiveLibraryExercise(values, phase: phase, before: first.editorDragID)
        })
    }

    private func phaseCard(_ phase: WorkoutPhaseKind) -> some View {
        let expanded = advanced
        let key = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: blocks, visiblePhases: visiblePhases, phase: phase,
            expanded: expanded, walking: activity == .walking
        )
        // Background store publications must not recalculate every phase,
        // interval summary and estimated duration of an unchanged recipe.
        let projection = phaseProjectionMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("WorkoutStudioPhaseProjection")
            defer { ATHLTHPerformance.end("WorkoutStudioPhaseProjection", id: signpost) }
            return ATHLTHStudioPhaseRenderRows.projection(for: key)
        }
        let rows = projection.rows
        let durationSeconds = projection.durationSeconds
        let displayRows = projection.displayRows
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 11) {
                Image(systemName: phase.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(bronze)
                    .frame(width: 39, height: 39)
                    .background(groupGoldIcon, in: RoundedRectangle(cornerRadius: 11))

                VStack(alignment: .leading, spacing: 3) {
                    Text(phase.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("\(rows.count) " +
                        ATHLTHLocalization.choose(english: "steps", norwegian: "deløkter") +
                        (durationSeconds.map { " · ~" + ATHLTHWorkoutDurationEstimator.conciseDuration($0) } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)

                Menu {
                    Button(role: .destructive) {
                        if rows.isEmpty {
                            onRemovePhase(phase)
                        } else {
                            phasePendingDeletion = phase
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Delete section", norwegian: "Slett kategori"
                        ), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(ink)
                        .frame(width: 35, height: 44)
                }
            }
            .padding(.horizontal, 10)

            if expanded {
                if rows.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "No exercises added", norwegian: "Ingen øvelser lagt til"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 15)
                } else {
                    // Group deduplication is precomputed once. LazyVStack
                    // mounts only the rows near the viewport, not all 35+
                    // individual gestures, menus and expensive labels.
                    LazyVStack(spacing: 3) {
                        ForEach(displayRows) { item in
                            nativeDragRow(id: item.block.editorDragID, phase: phase,
                                          isFormat: item.block.groupID != nil) {
                            switch item.kind {
                            case .strengthGroup(let groupID):
                                strengthGroupCard(groupID, rows: rows, phase: phase,
                                                  indexedMembers: projection.groups.members[groupID] ?? [],
                                                  explanation: projection.groups.strengthExplanation(groupID))
                            case .intervalGroup(let groupID):
                                intervalGroupCard(groupID, rows: rows, phase: phase,
                                                  groups: projection.groups)
                            case .strengthSets:
                                if let liveIndex = blocks.firstIndex(where: {
                                    $0.editorDragID == item.id
                                }) {
                                    ATHLTHStrengthGroupRow(
                                        block: $blocks[liveIndex],
                                        canMoveUp: item.position > 0,
                                        canMoveDown: item.position + 1 < rows.count,
                                        onEdit: { onEdit(item.id) },
                                        onDelete: { onRemove(item.id) },
                                        onMoveBy: { offset in
                                            let destination = item.position + offset
                                            guard rows.indices.contains(destination) else { return }
                                            onMove(item.id, phase, rows[destination].editorDragID)
                                        },
                                        onMoveToPhase: { destination in
                                            moveToPhase(item.id, destination)
                                        },
                                        onReorderMove: { point in
                                            liveReorder(item.id, finger: point)
                                        },
                                        onReorderEnd: { endLiveReorder(item.id) },
                                        position: item.position + 1,
                                        onReorderCancel: { cancelLiveReorder(item.id) },
                                        alwaysShowsSets: true,
                                        showsPosition: false,
                                        usesHostReorderGesture: true
                                    )
                                    .onGeometryChange(for: CGRect.self) { geometry in
                                        geometry.frame(in: .named("athlthWorkoutStudio"))
                                    } action: { _, frame in
                                        if dragGeometry.rowFrames[item.id] != frame {
                                            dragGeometry.rowFrames[item.id] = frame
                                        }
                                    }
                                    .overlay { reorderTargetMarker(item.id) }
                                    .opacity(draggingID == item.id ? 0.13 : 1)
                                }
                            case .step:
                                stepRow(
                                    item.block, position: item.position + 1,
                                    phase: phase, phaseRows: rows
                                )
                            }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                addContentMenu(phase)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
        }
        .padding(.top, 9)
        .padding(.bottom, expanded ? 3 : 9)
        .background(paper, in: RoundedRectangle(cornerRadius: 21))
        .overlay {
            RoundedRectangle(cornerRadius: 21)
                .strokeBorder(
                    libraryDropPhase == phase || dragDestination == .step(phase, nil) || dragDestination == .extractedStation(phase, nil) ? bronze :
                        (selectedPhase == phase ? workoutGold.opacity(0.70)
                        : workoutGold.opacity(0.27)),
                    lineWidth: libraryDropPhase == phase || dragDestination == .step(phase, nil) || dragDestination == .extractedStation(phase, nil) ? 2 : 1
                )
        }
        .dropDestination(for: String.self) { values, _ in
            libraryDropPhase = nil
            return receiveLibraryExercise(values, phase: phase)
        } isTargeted: { targeted in
            guard onDropLibraryExercise != nil || onNativeMove != nil else { return }
            if targeted { libraryDropPhase = phase }
            else if libraryDropPhase == phase { libraryDropPhase = nil }
        }
        .shadow(color: bronze.opacity(0.055), radius: 10, y: 5)
        .zIndex((outerCardDrag.activeID ?? draggingID).map { id in
            rows.contains { $0.editorDragID == id }
        } == true ? 5 : 0)
        .onGeometryChange(for: CGRect.self) { geometry in
            geometry.frame(in: .named("athlthWorkoutStudio"))
        } action: { _, frame in
            if dragGeometry.phaseFrames[phase] != frame { dragGeometry.phaseFrames[phase] = frame }
            outerCardDrag.phaseFrames[phase] = frame
        }
        .onDisappear { outerCardDrag.phaseFrames.removeValue(forKey: phase) }
    }

    /// Superset and circuit are separate persisted kinds, sharing one
    /// premium group editor and the same ordered workout execution engine.
    private func strengthGroupCard(
        _ id: UUID, rows: [WorkoutTemplateBlock], phase: WorkoutPhaseKind,
        indexedMembers: [ATHLTHStudioPhaseRenderRows.GroupIndex.Member], explanation: String
    ) -> some View {
        let kind = indexedMembers.first?.element.groupKind ?? .superset
        let matchingMembers = indexedMembers.filter { $0.element.groupKind == kind }
        let members = matchingMembers.map(\.element)
        let exercises = members.filter { $0.kind == .exercise }
        let rounds = min(max(members.first?.groupRounds ?? 1, 1), 20)
        let clock = members.first?.groupClockSeconds
        let annotation = ATHLTHStudioPhaseRenderRows.FlowAnnotation.strength(
            kind: kind, rounds: rounds, clockSeconds: clock)
        let guideWidth: CGFloat = annotation.map { $0.count > 3 ? 42 : 29 } ?? 15

        return VStack(alignment: .leading, spacing: 3) {
            formatHeader(first: members.first, phase: phase) {
                Button {
                    strengthFormatToAdjust = IntervalSelection(id: id)
                } label: {
                    HStack(spacing: 9) {
                    ATHLTHWorkoutFormatArtwork(kind: kind, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        Text(groupSummary(kind: kind, exerciseCount: exercises.count,
                                          rounds: rounds, clockSeconds: clock))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ink)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityHint(ATHLTHLocalization.choose(english: "Edit format settings", norwegian: "Rediger formatinnstillinger"))

                Menu {
                    if kind != .amrap && kind != .dropSet {
                        ForEach(1...20, id: \.self) { count in
                            Button("\(count) " + ATHLTHLocalization.choose(
                                english: kind == .emom ? "cycles" : "rounds",
                                norwegian: kind == .emom ? "sykluser" : "runder"
                            )) {
                                onSetSupersetRounds(id, count)
                            }
                        }
                        Divider()
                    }
                    if kind == .amrap {
                        ForEach([5, 8, 10, 12, 15, 20, 25, 30], id: \.self) { minutes in
                            Button("\(minutes) min") {
                                onSetGroupClock(id, Double(minutes * 60))
                            }
                        }
                        Divider()
                    }
                    if kind == .emom {
                        Menu(ATHLTHLocalization.choose(
                            english: "Time per station", norwegian: "Tid per stasjon"
                        )) {
                            ForEach([60, 90, 120, 180], id: \.self) { seconds in
                                Button("\(seconds) s") {
                                    onSetGroupClock(id, Double(seconds))
                                }
                            }
                        }
                        Divider()
                    }
                    if kind == .superset {
                        Menu(ATHLTHLocalization.choose(
                            english: "Station transition", norwegian: "Pause ved øvelsesbytte"
                        )) {
                            ForEach([0, 10, 15, 30, 45, 60], id: \.self) { seconds in
                                Button("\(seconds) s") {
                                    onSetStationTransition(id, seconds)
                                }
                            }
                        }
                        Divider()
                    }
                    Menu {
                        ForEach(WorkoutPhaseKind.allCases.filter {
                            $0 != .recovery
                        }) { target in
                            Button {
                                if let firstID = members.first?.editorDragID {
                                    moveToPhase(firstID, target)
                                }
                            } label: {
                                Label(target.title, systemImage: target.symbol)
                            }
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Move to section",
                            norwegian: "Flytt til øktdel"
                        ), systemImage: "arrow.up.arrow.down")
                    }
                    Divider()
                    Button {
                        onUngroupSuperset(id)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Ungroup", norwegian: "Løs opp gruppe"
                        ), systemImage: "square.stack.3d.up.slash")
                    }
                    Button(role: .destructive) {
                        onDeleteSuperset(id)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Delete \(kind.title)", norwegian: "Slett \(kind.title.lowercased())"
                        ), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 36, height: 44)
                        .foregroundStyle(ink)
                }
            }

            if exercises.count < kind.minimumStrengthExercises {
                Label(ATHLTHLocalization.choose(
                    english: kind == .circuit
                        ? "Add at least three exercises to complete the circuit."
                        : "Add exercises to complete this group.",
                    norwegian: kind == .circuit
                        ? "Legg til minst tre øvelser for å fullføre sirkeltreningen."
                        : "Legg til flere øvelser for å fullføre gruppen."
                ), systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            LazyVStack(spacing: 3) {
                ForEach(Array(matchingMembers.enumerated()), id: \.element.element.editorDragID) { index, indexed in
                    let member = indexed.element
                    let isRoundPause = kind.canInsertRoundPause &&
                        index == matchingMembers.count - 1 && member.isRestOrActiveRecovery
                    stepRow(
                        member, position: indexed.offset + 1, phase: phase,
                        phaseRows: rows,
                        titleOverride: isRoundPause
                            ? ATHLTHLocalization.choose(english: "Rest between rounds", norwegian: "Pause mellom rundene")
                            : nil,
                        groupMembers: members, groupMemberIndex: index
                    )
                    .anchorPreference(key: ATHLTHStudioFormatRowAnchors.self, value: .bounds) {
                        [index: $0]
                    }
                }
            }
            .padding(.leading, guideWidth)
            .overlayPreferenceValue(ATHLTHStudioFormatRowAnchors.self) { anchors in
                GeometryReader { geometry in
                    // Use a gap between adjacent, actually mounted rows so
                    // the label cannot obscure a station's connector.
                    let centers = anchors.mapValues { geometry[$0].midY }
                    let labelY = annotation == nil ? nil : ATHLTHStudioFormatFlow.labelCenter(
                        rowCenters: centers, height: geometry.size.height)
                    ZStack(alignment: .topLeading) {
                        ATHLTHStudioFormatFlow(rowCenters: centers, rowCount: members.count,
                                               labelY: labelY)
                            .stroke(bronze.opacity(0.65), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        if let annotation, let labelY {
                            Text(annotation)
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(bronze)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(width: guideWidth - 2)
                                .position(x: (guideWidth - 2) / 2, y: labelY)
                        }
                    }
                    .frame(width: guideWidth - 2, height: geometry.size.height)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            if kind.canInsertRoundPause &&
                !members.contains(where: { $0.isRestOrActiveRecovery }) {
                Button {
                    onAddRestToSuperset(phase, id)
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "pause.circle")
                            .foregroundStyle(bronze)
                        Text(ATHLTHLocalization.choose(
                            english: "Rest between rounds", norwegian: "Pause mellom rundene"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ink)
                        Spacer(minLength: 4)
                        Text("0 " + ATHLTHLocalization.choose(english: "sec", norwegian: "sek"))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: "plus.circle")
                            .foregroundStyle(bronze)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(groupGoldIcon, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-group-add-round-rest")
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Add a rest interval, then tap it to change duration.",
                    norwegian: "Legg til en pause og trykk på den for å endre varighet."))
            }

            if kind.allowsAdditionalStations || kind == .dropSet {
                Button {
                    if kind == .dropSet {
                        onAddDropStage(id)
                    } else {
                        onAddExerciseToSuperset(phase, id)
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: kind == .dropSet ? "Add weight drop" : "Add exercise",
                        norwegian: kind == .dropSet ? "Legg til vekttrinn" : "Legg til øvelse"
                    ), systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(bronze)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface),
                                in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }

            groupExplanationLine(
                title: kind.title,
                detail: explanation
            )
        }
        .overlay {
            if inlineSelectedID == id {
                RoundedRectangle(cornerRadius: 15).strokeBorder(workoutGold, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
    }

    private func strengthFormatDetails(_ id: UUID) -> some View {
        let members = blocks.filter { $0.groupID == id }
        let kind = members.first?.groupKind ?? .superset
        let rounds = min(max(members.first?.groupRounds ?? 1, 1), 20)
        let clock = members.first?.groupClockSeconds
        let transition = Int(members.first?.restBetweenSetsSeconds ?? 0)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ATHLTHWorkoutFormatArtwork(kind: kind, size: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(kind.title).font(.title2.weight(.semibold)).foregroundStyle(ink)
                            Text(groupSummary(kind: kind, exerciseCount: members.filter { $0.kind == .exercise }.count, rounds: rounds, clockSeconds: clock))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        if kind != .amrap && kind != .dropSet {
                            Stepper(value: Binding(
                                get: { rounds }, set: { onSetSupersetRounds(id, $0) }
                            ), in: 1...20) {
                                Text("\(rounds) " + ATHLTHLocalization.choose(
                                    english: kind == .emom ? "cycles" : "rounds",
                                    norwegian: kind == .emom ? "sykluser" : "runder"))
                            }
                        }
                        if kind == .amrap {
                            Stepper(value: Binding(
                                get: { Int((clock ?? 720) / 60) },
                                set: { onSetGroupClock(id, Double($0 * 60)) }
                            ), in: 1...60) {
                                Text(ATHLTHLocalization.choose(english: "Time limit", norwegian: "Tidsgrense") + " · \(Int((clock ?? 720) / 60)) min")
                            }
                        }
                        if kind == .emom {
                            Picker(ATHLTHLocalization.choose(english: "Time per station", norwegian: "Tid per stasjon"), selection: Binding(
                                get: { Int(clock ?? 60) }, set: { onSetGroupClock(id, Double($0)) }
                            )) {
                                ForEach(Array(Set([60, 90, 120, 180, Int(clock ?? 60)])).sorted(), id: \.self) { seconds in
                                    Text("\(seconds) s").tag(seconds)
                                }
                            }
                        }
                        if kind == .superset {
                            Picker(ATHLTHLocalization.choose(english: "Station transition", norwegian: "Pause ved øvelsesbytte"), selection: Binding(
                                get: { transition }, set: { onSetStationTransition(id, $0) }
                            )) {
                                ForEach(Array(Set([0, 10, 15, 30, 45, 60, transition])).sorted(), id: \.self) { seconds in
                                    Text("\(seconds) s").tag(seconds)
                                }
                            }
                        }
                        if kind.canInsertRoundPause {
                            let rest = members.last.flatMap { $0.isRestOrActiveRecovery ? $0 : nil }
                            HStack {
                                Text(ATHLTHLocalization.choose(english: "Rest between rounds", norwegian: "Pause mellom rundene"))
                                Spacer()
                                Text(rest?.durationSeconds.map { ATHLTHWorkoutDurationEstimator.conciseDuration($0) } ?? ATHLTHLocalization.choose(english: "None", norwegian: "Ingen"))
                                    .foregroundStyle(.secondary)
                            }
                            Text(ATHLTHLocalization.choose(
                                english: "Tap the recovery row in the workout to change its duration.",
                                norwegian: "Trykk på pausekortet i økten for å endre varigheten."
                            )).font(.caption).foregroundStyle(.secondary)
                        }
                        if kind == .dropSet {
                            Text(ATHLTHLocalization.choose(
                                english: "Weight and repetitions are edited in each weight stage.",
                                norwegian: "Vekt og repetisjoner redigeres på hvert vekttrinn."
                            )).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .tint(bronze)
                    .padding(14)
                    .background(paper, in: RoundedRectangle(cornerRadius: 16))
                    groupExplanationLine(title: kind.title, detail: ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(kind: kind, members: members))
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas).ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Format settings", norwegian: "Formatinnstillinger"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                        strengthFormatToAdjust = nil
                    }
                }
            }
        }
    }

    private func groupSummary(
        kind: WorkoutBlockGroupKind, exerciseCount: Int,
        rounds: Int, clockSeconds: TimeInterval?
    ) -> String {
        let count = "\(exerciseCount) " + ATHLTHLocalization.choose(
            english: kind == .dropSet ? "weight stages" : "exercises",
            norwegian: kind == .dropSet ? "vekttrinn" : "øvelser"
        )
        switch kind {
        case .emom:
            return count + " · \(rounds) " + ATHLTHLocalization.choose(
                english: "cycles", norwegian: "sykluser"
            ) + " · \(Int(clockSeconds ?? 60)) s " + ATHLTHLocalization.choose(
                english: "per station", norwegian: "per stasjon"
            )
        case .amrap:
            return count + " · \(Int((clockSeconds ?? 720) / 60)) min"
        case .dropSet:
            return count + " · " + ATHLTHLocalization.choose(
                english: "no rest", norwegian: "uten pause"
            )
        case .circuit, .superset, .intervals:
            return count + " · \(rounds) " + ATHLTHLocalization.choose(
                english: "rounds", norwegian: "runder"
            )
        }
    }

    /// Only two summary rows on the workout canvas; the complete ordered
    /// recipe remains editable in its own detail sheet.
    private func intervalGroupCard(
        _ id: UUID, rows: [WorkoutTemplateBlock], phase: WorkoutPhaseKind,
        groups: ATHLTHStudioPhaseRenderRows.GroupIndex
    ) -> some View {
        let members = groups.members[id] ?? []
        let summary = groups.intervalSummary(id)
        let compact = groups.compactInterval(id)

        return VStack(alignment: .leading, spacing: 3) {
            formatHeader(first: members.first?.element, phase: phase) {
                Button {
                    intervalToAdjust = IntervalSelection(id: id)
                } label: {
                    HStack(spacing: 9) {
                    ATHLTHWorkoutFormatArtwork(kind: .intervals, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(compact?.displayTitle ?? summary?.displayName ?? ATHLTHLocalization.choose(
                            english: "Interval sequence", norwegian: "Intervallrekke"
                        ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        if let summary {
                            Text("\(summary.rounds) " + ATHLTHLocalization.choose(
                                english: "efforts", norwegian: "drag"
                            ) + " · \(summary.recoveryCount) " +
                                ATHLTHLocalization.choose(
                                    english: "recoveries", norwegian: "pauser"
                                ) + (summary.exactSeconds.map {
                                    " · " + ATHLTHWorkoutDurationEstimator.conciseDuration($0)
                                } ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ink)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityIdentifier("athlth-interval-adjust")
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Adjust interval", norwegian: "Juster intervall"
                ))
                Menu {
                    // This sequence is presented locally by the studio. The
                    // optional host inspect action does not control its availability.
                    Button {
                        intervalDetails = IntervalSelection(id: id)
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Full interval sequence", norwegian: "Hele intervalloppsettet"), systemImage: "list.number")
                    }
                    .accessibilityIdentifier("athlth-interval-full-sequence")
                    Button {
                        intervalToAdjust = IntervalSelection(id: id)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Adjust whole interval",
                            norwegian: "Endre / juster intervall"
                        ), systemImage: "slider.horizontal.3")
                    }
                    Divider()
                    Button {
                        onCopyIntervalTargets(id)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Copy first effort targets to all efforts",
                            norwegian: "Kopier mål fra første drag til alle"
                        ), systemImage: "arrow.triangle.2.circlepath")
                    }
                    Menu {
                        ForEach(WorkoutPhaseKind.allCases.filter {
                            $0 != .recovery
                        }) { target in
                            Button {
                                if let firstID = members.first?.element.editorDragID {
                                    moveToPhase(firstID, target)
                                }
                            } label: {
                                Label(target.title, systemImage: target.symbol)
                            }
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Move to section",
                            norwegian: "Flytt til øktdel"
                        ), systemImage: "arrow.up.arrow.down")
                    }
                    Divider()
                    Button {
                        onUngroupIntervals(id)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Ungroup all steps", norwegian: "Løs opp gruppen"
                        ), systemImage: "square.stack.3d.up.slash")
                    }
                    Divider()
                    Button(role: .destructive) {
                        intervalPendingDeletion = id
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Delete entire interval",
                            norwegian: "Slett hele intervallen"
                        ), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 37, height: 44)
                        .foregroundStyle(ink)
                }
                .accessibilityIdentifier("athlth-interval-options")
            }

            if advanced {
                // Keep group-level dragging separate from individual step editing.
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(members.enumerated()), id: \.element.element.editorDragID) { offset, entry in
                        let member = entry.element
                        ATHLTHPlannedWorkoutStepRow(
                            block: member,
                            position: offset + 1,
                            canMoveUp: false,
                            canMoveDown: false,
                            onEdit: { onEdit(member.editorDragID) },
                            onDelete: {},
                            onMoveBy: { _ in },
                            onMoveToPhase: { _ in },
                            onReorderMove: { _ in },
                            onReorderEnd: {},
                            allowsStructuralEditing: false,
                            stepAccessibilityID: "athlth-interval-inline-step-\(offset + 1)",
                            showsPosition: false
                        )
                    }
                }
            } else if let compact {
                ATHLTHCompactIntervalRows(
                    compact: compact,
                    onEffort: {
                        intervalToAdjust = IntervalSelection(id: id, scopedRecovery: false)
                    },
                    onRecovery: {
                        intervalToAdjust = IntervalSelection(id: id, showRecovery: true, scopedRecovery: true)
                    },
                    flowAnnotation: summary.flatMap {
                        ATHLTHStudioPhaseRenderRows.FlowAnnotation.interval(efforts: $0.rounds)
                    },
                    showsPosition: false,
                    showsLibraryExercises: true
                )
            }
            if let summary {
                groupExplanationLine(
                    title: ATHLTHLocalization.choose(english: "Interval", norwegian: "Intervall"),
                    detail: ATHLTHStudioPhaseRenderRows.GroupExplanation.interval(summary, showsPosition: false)
                )
            }

        }
        .overlay {
            if inlineSelectedID == id {
                RoundedRectangle(cornerRadius: 15).strokeBorder(workoutGold, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
    }

    private func intervalDetailSheet(_ id: UUID) -> some View {
        let members = blocks.filter { $0.groupID == id }
        let index = ATHLTHStudioPhaseRenderRows.GroupIndex(members)
        let summary = index.intervalSummary(id)
        let compact = index.compactInterval(id)
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if let summary {
                        groupExplanationLine(
                            title: compact?.title ?? summary.displayName,
                            detail: ATHLTHStudioPhaseRenderRows.GroupExplanation.interval(summary, showsPosition: false)
                        )
                    }
                    // Keep the full canonical sequence individually editable
                    // and lazily rendered, using the same rows as the studio.
                    ForEach(Array(members.enumerated()), id: \.element.editorDragID) { offset, member in
                        ATHLTHPlannedWorkoutStepRow(
                            block: member,
                            position: offset + 1,
                            canMoveUp: false,
                            canMoveDown: false,
                            onEdit: {
                                intervalStepAfterDismiss = member.editorDragID
                                intervalDetails = nil
                            },
                            onDelete: {},
                            onMoveBy: { _ in },
                            onMoveToPhase: { _ in },
                            onReorderMove: { _ in },
                            onReorderEnd: {},
                            allowsStructuralEditing: false,
                            stepAccessibilityID: "athlth-interval-detail-step-\(offset + 1)",
                            showsPosition: false
                        )
                    }
                }
                .padding(16)
                .coordinateSpace(name: "athlthWorkoutStudio")
            }
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas).ignoresSafeArea())
            .accessibilityIdentifier("athlth-interval-detail-scroll")
            .navigationTitle(compact?.displayTitle ?? ATHLTHLocalization.choose(
                english: "Interval details", norwegian: "Intervalldetaljer"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                        intervalDetails = nil
                    }
                }
            }
        }
    }

    private func groupExplanationLine(title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            (Text(title + ": ").fontWeight(.semibold) + Text(detail))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(workoutGoldInk)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(groupGoldIcon, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func stepRow(
        _ block: WorkoutTemplateBlock,
        position: Int,
        phase: WorkoutPhaseKind,
        phaseRows: [WorkoutTemplateBlock]? = nil,
        editOverride: (() -> Void)? = nil,
        titleOverride: String? = nil,
        groupMembers: [WorkoutTemplateBlock]? = nil,
        groupMemberIndex: Int? = nil
    ) -> some View {
        // Reuse the containing phase snapshot. Re-filtering all blocks for
        // each of 35+ rows made rendering quadratic under parent updates.
        let rows = phaseRows ?? entries(in: phase)
        let supersetMembers = groupMembers ?? (block.groupKind?.isStrengthGroup == true
            ? rows.filter {
                $0.groupID == block.groupID && $0.groupKind == block.groupKind
            }
            : [])
        let supersetIndex = groupMembers != nil ? groupMemberIndex : supersetMembers.firstIndex(where: {
            $0.editorDragID == block.editorDragID
        })
        return ATHLTHPlannedWorkoutStepRow(
            block: block,
            position: position,
            canMoveUp: supersetIndex.map { $0 > 0 } ?? (position > 1),
            canMoveDown: supersetIndex.map { $0 + 1 < supersetMembers.count }
                ?? (position < rows.count),
            onEdit: editOverride ?? { onEdit(block.editorDragID) },
            onDelete: { onRemove(block.editorDragID) },
            onMoveBy: { delta in
                if let supersetIndex {
                    let target = supersetIndex + delta
                    guard supersetMembers.indices.contains(target) else { return }
                    onMoveSupersetMember(
                        block.editorDragID, supersetMembers[target].editorDragID
                    )
                } else {
                    let destination = position - 1 + delta
                    guard rows.indices.contains(destination) else { return }
                    onMove(block.editorDragID, phase, rows[destination].editorDragID)
                }
            },
            onMoveToPhase: { destination in
                if ATHLTHStudioBlockReorder.canExtractStation(block) && destination != phase {
                    cancelLiveReorder()
                    visiblePhases.insert(destination)
                    selectedPhase = destination
                    _ = actions.perform(.extractStation(block.editorDragID, destination, nil))
                } else {
                    moveToPhase(block.editorDragID, destination)
                }
            },
            onReorderMove: { point in
                if supersetIndex != nil {
                    liveReorderSupersetMember(block.editorDragID, finger: point)
                } else {
                    liveReorder(block.editorDragID, finger: point)
                }
            },
            onReorderEnd: { endLiveReorder(block.editorDragID) },
            titleOverride: titleOverride,
            onDuplicate: (block.kind == .run || block.kind == .exercise) && block.groupID == nil &&
                !block.isRestOrActiveRecovery && block.assessmentMethod == nil && block.compoundExerciseID == nil
                ? { onDuplicate(block.editorDragID) } : nil,
            onQuickEdit: block.groupID == nil && !block.isRestOrActiveRecovery && block.assessmentMethod == nil && (block.kind == .run || block.kind == .exercise) ? { _ = actions.perform(.quickEdit(block.editorDragID)) } : nil,
            onReplace: block.kind == .exercise && (block.repetitions ?? 0) > 0 && block.durationSeconds == nil && block.individualSetTargets?.isEmpty != false && block.compoundExerciseID == nil && block.sourceLoadAlternativesKilograms?.isEmpty != false && (block.groupKind == nil || block.groupKind == .circuit || block.groupKind == .superset) ? { _ = actions.perform(.replaceExercise(block.editorDragID)) } : nil,
            onInfo: block.exerciseID != nil || block.exerciseSlug != nil ? { _ = actions.perform(.exerciseInfo(block.editorDragID)) } : nil,
            onReorderCancel: { cancelLiveReorder(block.editorDragID) },
            showsPosition: false,
            usesHostReorderGesture: advanced && block.groupID == nil && routeAsWholeWorkout == nil
        )
        .overlay {
            if inlineSelectedID == block.editorDragID {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(workoutGold, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(inlineSelectedID == block.editorDragID ? .isSelected : [])
        .onGeometryChange(for: CGRect.self) { geometry in
            geometry.frame(in: .named("athlthWorkoutStudio"))
        } action: { _, frame in
            if dragGeometry.rowFrames[block.editorDragID] != frame {
                dragGeometry.rowFrames[block.editorDragID] = frame
            }
        }
        .overlay { reorderTargetMarker(block.editorDragID) }
        .opacity(draggingID == block.editorDragID ? 0.13 : 1)
    }

    private func moveToPhase(_ id: UUID, _ phase: WorkoutPhaseKind) {
        // Shared canonical move for exercise, rest, interval and strength.
        // The underlying recipe changes, not merely this card's position.
        visiblePhases.insert(phase)
        selectedPhase = phase
        onMove(id, phase, nil)
    }

    /// Start once and update only the floating view's position per gesture event.
    private func trackReorder(_ id: UUID, finger: CGPoint) -> CGFloat? {
        guard outerCardDrag.activeID == nil else { return nil }
        if draggingID == nil {
            guard let startFrame = dragGeometry.rowFrames[id] else { return nil }
            dragFingerOffsetY = finger.y - startFrame.midY
            dragMotion.center = CGPoint(x: startFrame.midX, y: startFrame.midY)
            dragDestination = nil
            draggingID = id
        }
        guard draggingID == id else { return nil }
        let centerY = finger.y - dragFingerOffsetY
        dragMotion.center = CGPoint(x: dragMotion.center.x, y: centerY)
        return centerY
    }

    private func updateReorderDestination(_ destination: ReorderDestination?) {
        if dragDestination != destination { dragDestination = destination }
    }

    private func crossedNeighbor(
        in rows: [WorkoutTemplateBlock], source id: UUID, centerY: CGFloat
    ) -> UUID? {
        guard let index = rows.firstIndex(where: { $0.editorDragID == id }) else { return nil }
        if let crossed = rows.dropFirst(index + 1).last(where: { neighbor in
            guard let frame = dragGeometry.rowFrames[neighbor.editorDragID] else { return false }
            return centerY >= frame.midY
        }) {
            return crossed.editorDragID
        }
        return rows.prefix(index).first(where: { neighbor in
            guard let frame = dragGeometry.rowFrames[neighbor.editorDragID] else { return false }
            return centerY <= frame.midY
        })?.editorDragID
    }

    /// Reorder inside the format, or explicitly extract a station when
    /// dropping on another workout phase. Never move the whole group here.
    private func liveReorderSupersetMember(_ id: UUID, finger: CGPoint) {
        guard let block = blocks.first(where: { $0.editorDragID == id }),
              let groupID = block.groupID,
              block.groupKind?.isStrengthGroup == true,
              block.kind == .exercise,
              let centerY = trackReorder(id, finger: finger) else { return }
        let members = blocks.filter {
            $0.groupID == groupID && $0.groupKind == block.groupKind && $0.kind == .exercise
        }
        guard let first = members.first, let last = members.last,
              let firstFrame = dragGeometry.rowFrames[first.editorDragID],
              let lastFrame = dragGeometry.rowFrames[last.editorDragID],
              centerY >= firstFrame.minY - 12, centerY <= lastFrame.maxY + 12 else {
            guard ATHLTHStudioBlockReorder.canExtractStation(block),
                  let destination = phases.first(where: { phase in
                      guard phase != presentationPhase(for: block),
                            let frame = dragGeometry.phaseFrames[phase] else { return false }
                      return centerY >= frame.minY && centerY <= frame.maxY
                  }) else {
                updateReorderDestination(nil)
                return
            }
            let target = entries(in: destination).compactMap { row -> (UUID, CGFloat)? in
                guard let frame = dragGeometry.rowFrames[row.editorDragID],
                      let phaseFrame = dragGeometry.phaseFrames[destination],
                      phaseFrame.intersects(frame) else { return nil }
                return (row.editorDragID, abs(frame.midY - centerY))
            }.min(by: { $0.1 < $1.1 })?.0
            updateReorderDestination(.extractedStation(destination, target))
            return
        }
        updateReorderDestination(crossedNeighbor(in: members, source: id, centerY: centerY).map {
            .member($0)
        })
    }

    private func liveReorder(_ id: UUID, finger: CGPoint) {
        guard let item = blocks.first(where: { $0.editorDragID == id }),
              let centerY = trackReorder(id, finger: finger) else { return }
        let currentPhase = presentationPhase(for: item)
        guard let destination = phases.first(where: { phase in
            guard let frame = dragGeometry.phaseFrames[phase] else { return false }
            return centerY >= frame.minY && centerY <= frame.maxY
        }) else {
            updateReorderDestination(nil)
            return
        }
        let rows = entries(in: destination)
        if destination == currentPhase {
            updateReorderDestination(crossedNeighbor(in: rows, source: id, centerY: centerY).map {
                .step(destination, $0)
            })
        } else {
            // Choose the nearest mounted row; an empty/collapsed phase
            // remains a valid drop destination using the shared phase policy.
            let target = rows.compactMap { row -> (UUID, CGFloat)? in
                guard let frame = dragGeometry.rowFrames[row.editorDragID],
                      let phaseFrame = dragGeometry.phaseFrames[destination],
                      phaseFrame.intersects(frame) else { return nil }
                return (row.editorDragID, abs(frame.midY - centerY))
            }.min(by: { $0.1 < $1.1 })?.0
            updateReorderDestination(.step(destination, target))
        }
    }

    @ViewBuilder
    private func reorderTargetMarker(_ id: UUID) -> some View {
        if let source = draggingID,
           let sourceIndex = blocks.firstIndex(where: { $0.editorDragID == source }),
           let targetIndex = blocks.firstIndex(where: { $0.editorDragID == id }),
           (dragDestination == .member(id) ||
            (dragDestination == .step(presentationPhase(for: blocks[targetIndex]), id)) ||
            (dragDestination == .extractedStation(presentationPhase(for: blocks[targetIndex]), id))) {
            VStack(spacing: 0) {
                if sourceIndex < targetIndex { Spacer(minLength: 0) }
                Capsule().fill(workoutGold).frame(height: 3).padding(.horizontal, 6)
                if sourceIndex > targetIndex { Spacer(minLength: 0) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func cancelLiveReorder(_ id: UUID? = nil) {
        guard let active = draggingID, id == nil || id == active else { return }
        // Never animate the removal of the lifted card. In particular a
        // cancelled gesture must not leave an opaque preview over the editor.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            draggingID = nil
            dragDestination = nil
            dragFingerOffsetY = 0
        }
    }

    private func endLiveReorder(_ id: UUID) {
        guard draggingID == id else { return }
        let destination = dragDestination
        cancelLiveReorder(id)
        // One canonical move, one recipe normalization and draft checkpoint.
        // No mutation can destroy the row that owns an in-flight gesture.
        switch destination {
        case .step(let phase, let target):
            if let item = blocks.first(where: { $0.editorDragID == id }),
               presentationPhase(for: item) != phase {
                visiblePhases.insert(phase)
                selectedPhase = phase
            }
            onMove(id, phase, target)
        case .member(let target):
            onMoveSupersetMember(id, target)
        case .extractedStation(let phase, let target):
            visiblePhases.insert(phase)
            selectedPhase = phase
            _ = actions.perform(.extractStation(id, phase, target))
        case nil:
            break
        }
    }

    private func addContentMenu(_ phase: WorkoutPhaseKind) -> some View {
        Button {
            openAddPage(.root, phase: phase)
        } label: {
            Label(ATHLTHLocalization.choose(
                english: usesActivityActions ? "Add content" : "Add exercise, workout or route",
                norwegian: usesActivityActions ? "Legg til innhold" : "Legg til øvelse, økt eller rute"
            ), systemImage: "plus")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(bronze)
            .frame(maxWidth: .infinity, minHeight: 45)
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface),
                        in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-studio-open-stable-add-sheet")
    }

    @ViewBuilder
    private func addSheetOptions(for phase: WorkoutPhaseKind) -> some View {
        if usesActivityActions {
            if activity == .strength || (activity == nil && allowsStrengthForms) {
                addSheetRow(ATHLTHLocalization.choose(english: "Free strength", norwegian: "Fri styrkeøkt"), "dumbbell", action: .freeStrength(phase))
            }
            addSheetRow(ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"), "figure.run", action: .run(phase))
            addSheetRow(ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå"), "figure.walk", action: .walk(phase))
            addSheetRow(ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse"), activity == .strength || activity == nil ? "dumbbell" : "figure.run", action: .exercise(phase))
            if activity != .strength {
                addSheetRow(ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"), "map", action: .route(phase))
            }
            addSheetRow(ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt"), "books.vertical", action: .workout(phase))
            addPageRow(ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"), "pause", page: .recovery)
            trainingFormSection(for: phase)
            Divider().padding(.vertical, 4)
            addSheetRow(ATHLTHLocalization.choose(english: "Add other", norwegian: "Legg til annet"), "square.grid.2x2", action: .other(phase))
        } else {
        if activity != .strength {
            addSheetRow(
                ATHLTHLocalization.choose(
                    english: "Running activity", norwegian: "Løpeaktivitet"
                ), "figure.run", action: .run(phase)
            )
        }
        addSheetRow(
            ATHLTHLocalization.choose(
                english: "Exercise from library", norwegian: "Øvelse fra bibliotek"
            ), "dumbbell", action: .exercise(phase)
        )
        if activity == .strength {
            addSheetRow(
                ATHLTHLocalization.choose(
                    english: "Free strength training", norwegian: "Fri styrketrening"
                ), "stopwatch", action: .freeStrength(phase)
            )
        }
        if activity != .running {
            addSheetRow(
                ATHLTHLocalization.choose(
                    english: "Complete workout", norwegian: "Hel treningsøkt"
                ), "rectangle.stack", action: .workout(phase)
            )
        }
        trainingFormSection(for: phase)
        addSheetRow(
            ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
            "pause", action: .rest(phase)
        )
        addSheetRow(
            ATHLTHLocalization.choose(
                english: "Active recovery", norwegian: "Aktiv joggepause"
            ), "figure.walk", action: .activeRest(phase)
        )
        addSheetRow(
            ATHLTHLocalization.choose(english: "Choose route", norwegian: "Velg rute"),
            "map", action: .route(phase)
        )
        addSheetRow(
            ATHLTHLocalization.choose(english: "Create route", norwegian: "Lag egen rute"),
            "pencil.and.scribble", action: .buildRoute(phase)
        )
        }
    }

    @ViewBuilder
    private func trainingFormSection(for phase: WorkoutPhaseKind) -> some View {
        if advanced {
            Text(ATHLTHLocalization.choose(english: "WORKOUT FORMATS", norwegian: "FORMAT"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(bronze)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            trainingFormRows(for: phase)
        } else {
            addPageRow(ATHLTHLocalization.choose(english: "Format", norwegian: "Format"),
                       "square.stack.3d.up", page: .trainingForms)
                .accessibilityIdentifier("athlth-studio-training-forms")
        }
    }

    private func trainingFormRows(for phase: WorkoutPhaseKind) -> some View {
        VStack(spacing: 13) {
            ForEach(ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: allowsStrengthForms), id: \.self) { kind in
                ATHLTHWorkoutFormatRow(kind: kind) {
                    guard queuedAddAction == nil, addSheetRequest != nil else { return }
                    queuedAddAction = .format(phase, kind)
                    addSheetRequest = nil
                }
            }
        }
    }

    @ViewBuilder
    private func addSubpage(_ page: AddPage, for phase: WorkoutPhaseKind) -> some View {
        switch page {
        case .root: EmptyView()
        case .trainingForms:
            trainingFormRows(for: phase)
        case .recovery:
            addSheetRow(ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"), "pause", action: .rest(phase))
            addSheetRow(ATHLTHLocalization.choose(english: "Active rest", norwegian: "Aktiv pause"), "figure.walk", action: .activeRest(phase))
        case .runningMode:
            addSheetRow(ATHLTHLocalization.choose(english: "Custom intervals", norwegian: "Egendefinert intervall"), "repeat", action: .intervals(phase))
            ForEach(ATHLTHRunningExercisePreset.allCases.filter { $0 != .running }) { preset in
                addSheetRow(preset.title, "figure.run", action: .runningPreset(phase, preset))
            }
        case .strengthMode:
            addSheetRow(WorkoutBlockGroupKind.superset.title, WorkoutBlockGroupKind.superset.symbol, action: .superset(phase))
            addSheetRow(WorkoutBlockGroupKind.circuit.title, WorkoutBlockGroupKind.circuit.symbol, action: .circuit(phase))
            ForEach([WorkoutBlockGroupKind.emom, .amrap, .dropSet], id: \.self) { kind in
                addSheetRow(kind.title, kind.symbol, action: .strengthMode(phase, kind))
            }
        }
    }

    private func addPageRow(_ title: String, _ symbol: String, page: AddPage) -> some View {
        Button { addSubpageOverride = page } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol).foregroundStyle(bronze).frame(width: 28)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(ink)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(bronze)
            }
            .padding(.horizontal, 15)
            .frame(minHeight: 53)
            .background(paper, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
    }

    private func addSheetRow(
        _ title: String,
        _ icon: String,
        action: AddSheetAction
    ) -> some View {
        Button {
            guard queuedAddAction == nil, addSheetRequest != nil else { return }
            queuedAddAction = action
            addSheetRequest = nil
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(bronze)
                    .frame(width: 28)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(bronze.opacity(0.7))
            }
            .padding(.horizontal, 15)
            .frame(minHeight: 53)
            .background(paper, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
    }

    private func performQueuedAddAction() {
        guard let action = queuedAddAction else { return }
        queuedAddAction = nil
        switch action {
        case let .format(phase, kind): _ = actions.perform(ATHLTHWorkoutFormatCatalogue.action(kind, phase: phase))
        case .run(let phase): onAddRun(phase)
        case .walk(let phase): onAddWalk(phase)
        case .exercise(let phase): onAddExercise(phase)
        case .freeStrength(let phase): onAddFreeStrength(phase)
        case .superset(let phase): onAddSuperset(phase)
        case .circuit(let phase): onAddCircuit(phase)
        case let .strengthMode(phase, kind): onAddStrengthMode(phase, kind)
        case .workout(let phase): onAddWorkout(phase)
        case .intervals(let phase): onAddIntervals(phase)
        case .runningPreset(let phase, let preset): onAddRunningPreset(phase, preset)
        case .rest(let phase): onAddRest(phase)
        case .activeRest(let phase): onAddActiveRest(phase)
        case .route(let phase): onSelectRoute(phase)
        case .buildRoute(let phase): onBuildRoute(phase)
        case .other(let phase): onAddOther(phase)
        }
    }

}


/// Scope the library's publications and search state to the iPad panel.
/// The main timeline must not observe library refreshes when it doesn't use them.
struct ATHLTHStudioDragExerciseLibrary: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @State private var showingDragLibrary = false
    @State private var dragLibraryQuery = ""
    var vertical = false
    let onSelect: (UUID) -> Void
    private var bronze: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }
    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showingDragLibrary.toggle()
            } label: {
                HStack {
                    Label(ATHLTHLocalization.choose(english: "Exercise library", norwegian: "Øvelsesbibliotek"),
                          systemImage: "dumbbell")
                    Spacer()
                    Image(systemName: showingDragLibrary ? "chevron.up" : "chevron.down")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(bronze)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            if showingDragLibrary {
                TextField(ATHLTHLocalization.choose(english: "Search exercises", norwegian: "Søk øvelser"),
                          text: $dragLibraryQuery)
                    .textFieldStyle(.roundedBorder)
                Text(ATHLTHLocalization.choose(english: "Drag into a workout section, or tap to add to the selected section.",
                                                norwegian: "Dra inn i en kategori, eller trykk for å legge til i valgt kategori."))
                    .font(.caption).foregroundStyle(.secondary)
                let query = dragLibraryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                let entries = exerciseLibrary.selectableExercises.lazy.filter {
                    query.isEmpty || exerciseLibrary.localizedExerciseName($0).localizedStandardContains(query)
                }.prefix(50)
                if entries.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "No matching exercises", norwegian: "Ingen øvelser funnet"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if vertical {
                    LazyVStack(spacing: 7) {
                        ForEach(Array(entries), id: \.id) { entry in
                            libraryTile(entry)
                        }
                    }
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 8) {
                            ForEach(Array(entries), id: \.id) { entry in
                                libraryTile(entry)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .athlthPlanCard(radius: 19)
        .accessibilityIdentifier("athlth-ipad-exercise-drag-library")
    }

    private func libraryTile(_ entry: ExerciseLibraryEntry) -> some View {
        Button {
            onSelect(entry.id)
        } label: {
            HStack(spacing: 8) {
                ExerciseArtwork(entry: entry, size: 42).equatable()
                Text(exerciseLibrary.localizedExerciseName(entry))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: "plus.circle").foregroundStyle(bronze)
            }
            .frame(minHeight: 44)
            .frame(maxWidth: vertical ? .infinity : 150, alignment: .leading)
            .padding(8)
            .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .draggable(ATHLTHStudioDragPayload.exercise(entry.id).encoded)
        .accessibilityHint(ATHLTHLocalization.choose(english: "Drag to a workout section or tap to add.", norwegian: "Dra til en øktdel eller trykk for å legge til."))
    }
}

/// Layout anchors are resolved locally by the enclosing format, never
/// published into editor state. Lazy rows contribute only while mounted.
private struct ATHLTHStudioFormatRowAnchors: PreferenceKey {
    static var defaultValue: [Int: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [Int: Anchor<CGRect>],
                       nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

/// Draw a continuous spine and one branch at each actual row center.
/// Only the final authored row gets an arrow; a partially mounted lazy
/// stack must not suggest that an intermediate station ends the format.
private struct ATHLTHStudioFormatFlow: Shape {
    let rowCenters: [Int: CGFloat]
    let rowCount: Int
    let labelY: CGFloat?

    static func labelCenter(rowCenters: [Int: CGFloat], height: CGFloat) -> CGFloat? {
        let centers = rowCenters.values.sorted()
        guard centers.count >= 2 else { return nil }
        return zip(centers, centers.dropFirst()).compactMap { first, second -> CGFloat? in
            guard second - first >= 24 else { return nil }
            return (first + second) / 2
        }.min { abs($0 - height / 2) < abs($1 - height / 2) }
    }

    func path(in rect: CGRect) -> Path {
        guard rowCount > 0, !rowCenters.isEmpty, rect.height > 0 else { return Path() }
        let left = labelY == nil ? rect.minX + 2 : rect.midX
        let right = rect.maxX - 1
        func y(_ center: CGFloat) -> CGFloat {
            min(rect.maxY, max(rect.minY, rect.minY + center))
        }
        let first = rowCenters[0].map(y) ?? rect.minY
        let last = rowCenters[rowCount - 1].map(y) ?? rect.maxY
        var path = Path()
        let start = min(first, last), end = max(first, last)
        path.move(to: CGPoint(x: left, y: start))
        if let labelY, labelY - 9 > start, labelY + 9 < end {
            path.addLine(to: CGPoint(x: left, y: labelY - 9))
            path.move(to: CGPoint(x: left, y: labelY + 9))
        }
        path.addLine(to: CGPoint(x: left, y: end))

        for index in rowCenters.keys.sorted() {
            guard let center = rowCenters[index] else { continue }
            let rowY = y(center)
            path.move(to: CGPoint(x: left, y: rowY))
            path.addLine(to: CGPoint(x: right, y: rowY))
            if index == rowCount - 1 {
                path.move(to: CGPoint(x: right - 4, y: rowY - 4))
                path.addLine(to: CGPoint(x: right, y: rowY))
                path.addLine(to: CGPoint(x: right - 4, y: rowY + 4))
            }
        }
        return path
    }
}

private struct ATHLTHStudioRowDropTarget: ViewModifier {
    let receive: ([String]) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if targeted {
                    Capsule().fill(ATHLTHTheme.planGoldInk)
                        .frame(height: 4)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: String.self) { values, _ in
                receive(values)
            } isTargeted: { targeted = $0 }
    }
}
