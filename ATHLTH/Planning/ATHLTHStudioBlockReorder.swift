import Foundation
import SwiftUI
import Observation
import UIKit

/// Reorder one workout step or its entire interval/superset group.
/// The stored timeline, not just its visual position, is updated.
enum ATHLTHStudioBlockReorder {
    /// Moving a station is distinct from moving the format header.
    /// A drop-set stage is not an independent station and remains atomic.
    static func canExtractStation(_ block: WorkoutTemplateBlock) -> Bool {
        guard block.kind == .exercise, block.groupID != nil else { return false }
        switch block.groupKind {
        case .circuit, .superset, .emom, .amrap: return true
        default: return false
        }
    }

    static func extractingStation(
        _ id: UUID, to phase: WorkoutPhaseKind, over target: UUID?,
        in source: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        guard let index = source.firstIndex(where: { $0.editorDragID == id }),
              canExtractStation(source[index]), let group = source[index].groupID,
              target != id else { return source }
        var detached = source[index]
        detached.groupID = nil
        detached.groupKind = nil
        detached.groupRounds = nil
        detached.groupClockSeconds = nil
        detached.executionGroupKind = nil
        detached.executionGroupID = nil
        detached.executionRound = nil
        detached.executionTotalRounds = nil
        detached.executionGroupClockSeconds = nil
        detached.executionStationCount = nil
        detached.sourceSupersetGroupIndex = nil
        detached.restBetweenSetsSeconds = nil
        detached.setCount = max(1, detached.individualSetTargets?.count ?? 1)
        var prepared = source
        prepared[index] = detached
        // A group with no remaining stations must not retain an orphaned pause.
        if !prepared.contains(where: { $0.groupID == group && $0.kind == .exercise }) {
            prepared.removeAll { $0.groupID == group }
        }
        let safeTarget = target.flatMap { candidate in
            prepared.contains(where: { $0.editorDragID == candidate }) ? candidate : nil
        }
        return moving(id, to: phase, over: safeTarget, in: prepared)
    }

    /// Resolve overview card identities (whole format or ordinary block) into
    /// canonical recipe IDs. A different phase is a valid destination.
    static func movingOverviewSection(
        _ id: UUID, to phase: WorkoutPhaseKind, over target: UUID?,
        in source: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        guard id != target,
              let block = source.first(where: { ($0.groupID ?? $0.editorDragID) == id }) else { return source }
        func isMovable(_ block: WorkoutTemplateBlock) -> Bool {
            block.groupID != nil || (block.compoundExerciseID == nil &&
                block.assessmentMethod == nil && !block.isRestOrActiveRecovery &&
                (block.kind == .run || block.kind == .exercise))
        }
        guard isMovable(block) else { return source }
        var targetBlock: WorkoutTemplateBlock?
        if let target {
            guard let match = source.first(where: { ($0.groupID ?? $0.editorDragID) == target }),
                  isMovable(match), match.resolvedPhase == phase else { return source }
            targetBlock = match
        }
        return moving(block.editorDragID, to: phase, over: targetBlock?.editorDragID, in: source,
                      carryingPause: true)
    }

    static func moving(
        _ id: UUID,
        to phase: WorkoutPhaseKind,
        over targetID: UUID?,
        in source: [WorkoutTemplateBlock],
        insertBeforeTarget: Bool = false,
        carryingPause: Bool = false
    ) -> [WorkoutTemplateBlock] {
        guard let original = source.firstIndex(where: { $0.editorDragID == id }) else {
            return source
        }

        let groupID = source[original].groupID
        // The overview shows an exercise and its pause as one card.
        func ownPause(of index: Int, in blocks: [WorkoutTemplateBlock]) -> Int? {
            guard carryingPause, blocks.indices.contains(index + 1),
                  blocks[index].groupID == nil, !blocks[index].isRestOrActiveRecovery,
                  blocks[index + 1].groupID == nil, blocks[index + 1].isRestOrActiveRecovery else { return nil }
            return index + 1
        }
        let movingIndices = source.indices.filter { index in
            if let groupID { return source[index].groupID == groupID }
            return index == original || index == ownPause(of: original, in: source)
        }
        let movingIDs = Set(movingIndices.map { source[$0].editorDragID })
        if let targetID, movingIDs.contains(targetID) { return source }

        let members = movingIndices.map { index -> WorkoutTemplateBlock in
            var item = source[index]
            item.phase = phase
            return item
        }
        var remaining = source.filter { !movingIDs.contains($0.editorDragID) }

        let destination: Int
        if let targetID,
           let oldTargetIndex = source.firstIndex(where: { $0.editorDragID == targetID }),
           let targetIndex = remaining.firstIndex(where: { $0.editorDragID == targetID }) {
            let target = remaining[targetIndex]
            // Do not split an existing group while dropping on any member.
            let groupIndices = remaining.indices.filter { index in
                guard let group = target.groupID else {
                    return index == targetIndex || index == ownPause(of: targetIndex, in: remaining)
                }
                return remaining[index].groupID == group
            }
            let movingDown = !insertBeforeTarget && movingIndices[0] < oldTargetIndex
            destination = movingDown
                ? (groupIndices.last ?? targetIndex) + 1
                : (groupIndices.first ?? targetIndex)
        } else {
            destination = ATHLTHWorkoutPhasePlacement.insertionIndex(
                for: phase, in: remaining
            )
        }
        remaining.insert(contentsOf: members, at: destination)
        return remaining.enumerated().map { index, block in
            ATHLTHWorkoutPhasePlacement.renumbered(block, sequence: index + 1)
        }
    }
}


/// Native drag tokens carry only opaque library/recipe identifiers, never
/// health data or exercise prescriptions. A move is valid only in the editor
/// which issued its transient token; other windows may only copy library items.
enum ATHLTHStudioDragPayload: Equatable {
    case exercise(UUID)
    case block(editor: UUID, id: UUID)

    var encoded: String {
        switch self {
        case .exercise(let id):
            return "athlth-exercise:" + id.uuidString
        case .block(let editor, let id):
            return "athlth-block:" + editor.uuidString + ":" + id.uuidString
        }
    }

    static func decode(_ values: [String]) -> Self? {
        guard values.count == 1, let value = values.first, value.utf8.count <= 100 else { return nil }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2, parts[0] == "athlth-exercise",
           let id = UUID(uuidString: String(parts[1])) {
            return .exercise(id)
        }
        if parts.count == 3, parts[0] == "athlth-block",
           let editor = UUID(uuidString: String(parts[1])),
           let id = UUID(uuidString: String(parts[2])) {
            return .block(editor: editor, id: id)
        }
        return nil
    }

    func localBlockID(in editor: UUID) -> UUID? {
        guard case .block(let source, let id) = self, source == editor else { return nil }
        return id
    }
}


/// The row remains the real, full-size SwiftUI card. Its layout position
/// moves with the recipe, while only its rendering offset tracks the finger.
/// Geometry is measured outside that offset, never from a drag preview.
@Observable final class ATHLTHLiveCardDrag {
    struct Row: Equatable {
        let id: UUID
        let phase: WorkoutPhaseKind
    }

    enum Destination: Equatable {
        case row(Row)
        case phase(WorkoutPhaseKind)
    }

    private(set) var activeID: UUID?
    private(set) var center: CGPoint = .zero
    private(set) var activeFrame: CGRect = .zero
    @ObservationIgnored var frames: [UUID: CGRect] = [:]
    @ObservationIgnored var gripFrames: [UUID: CGRect] = [:]

    func containsGrip(at point: CGPoint) -> Bool {
        gripFrames.contains { entry in
            guard let row = frames[entry.key] else { return false }
            return row.contains(point) && entry.value.contains(point)
        }
    }
    @ObservationIgnored var phaseFrames: [WorkoutPhaseKind: CGRect] = [:]
    @ObservationIgnored var originalBlocks: [WorkoutTemplateBlock] = []
    @ObservationIgnored var originalPhases: Set<WorkoutPhaseKind> = []
    @ObservationIgnored private var grabOffset: CGPoint = .zero
    @ObservationIgnored private var lastFinger: CGPoint = .zero

    func record(_ id: UUID, frame: CGRect) {
        frames[id] = frame
        if activeID == id && activeFrame != frame { activeFrame = frame }
    }

    func begin(at point: CGPoint, rows: [Row], blocks: [WorkoutTemplateBlock],
               phases: Set<WorkoutPhaseKind>, gripWidth: CGFloat, gripHeight: CGFloat? = nil) -> Bool {
        guard activeID == nil,
              let row = rows.first(where: { row in
                  guard let frame = frames[row.id], frame.contains(point),
                        point.x <= frame.minX + gripWidth else { return false }
                  return gripHeight.map { point.y <= frame.minY + $0 } ?? true
              }), let frame = frames[row.id] else { return false }
        originalBlocks = blocks
        originalPhases = phases
        activeFrame = frame
        center = CGPoint(x: frame.midX, y: frame.midY)
        grabOffset = CGPoint(x: point.x - frame.midX, y: point.y - frame.midY)
        lastFinger = point
        activeID = row.id
        return true
    }

    func track(_ point: CGPoint) -> CGFloat {
        let direction = point.y - lastFinger.y
        lastFinger = point
        let nextCenter = CGPoint(x: point.x - grabOffset.x, y: point.y - grabOffset.y)
        if center != nextCenter { center = nextCenter }
        return direction
    }

    func destination(rows: [Row], direction: CGFloat, point: CGPoint,
                     emptyPhaseOnly: Bool = false) -> Destination? {
        guard let activeID, let index = rows.firstIndex(where: { $0.id == activeID }),
              abs(direction) >= 0.5 else { return nil }
        let current = rows[index].phase
        // A heading (or an empty section in the builder) is a real landing
        // target, even if that phase contains no mounted exercise.
        if let phase = WorkoutPhaseKind.allCases.first(where: { phase in
            guard phase != current, let frame = phaseFrames[phase],
                  frame.minY <= point.y, point.y <= frame.maxY else { return false }
            return !emptyPhaseOnly || !rows.contains(where: { $0.phase == phase })
        }) {
            return .phase(phase)
        }
        return Self.crossedRow(rows: rows, source: activeID, frames: frames,
                               centerY: center.y, direction: direction).map(Destination.row)
    }

    static func crossedRow(rows: [Row], source: UUID, frames: [UUID: CGRect],
                           centerY: CGFloat, direction: CGFloat) -> Row? {
        guard let index = rows.firstIndex(where: { $0.id == source }) else { return nil }
        if direction > 0 {
            return rows.dropFirst(index + 1).last { row in
                frames[row.id].map { centerY >= $0.midY + 3 } ?? false
            }
        }
        if direction < 0 {
            return rows.prefix(index).first { row in
                frames[row.id].map { centerY <= $0.midY - 3 } ?? false
            }
        }
        return nil
    }

    func reset() {
        activeID = nil
        originalBlocks = []
        originalPhases = []
    }
}

struct ATHLTHLiveCardDragModifier: ViewModifier {
    let drag: ATHLTHLiveCardDrag
    let id: UUID
    let coordinateSpace: String

    func body(content: Content) -> some View {
        let active = drag.activeID == id
        ZStack {
            content
                .shadow(color: active ? .black.opacity(0.16) : .clear, radius: 12, y: 6)
                .offset(x: active ? drag.center.x - drag.activeFrame.midX : 0,
                        y: active ? drag.center.y - drag.activeFrame.midY : 0)
                .animation(nil, value: drag.activeID)
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(coordinateSpace))
        } action: { _, frame in
            drag.record(id, frame: frame)
        }
        .onDisappear {
            if drag.activeID != id {
                drag.frames.removeValue(forKey: id)
                drag.gripFrames.removeValue(forKey: id)
            }
        }
        .zIndex(active ? 100 : 0)
    }
}


/// The enclosing scroll view owns a stable recognizer, but only touches
/// beginning inside a real grip enter recognition. All other touches
/// go directly to native scrolling or the corresponding control.
struct ATHLTHGripReorderRecognizer: UIViewRepresentable {
    let enabled: Bool
    let canBegin: (CGPoint) -> Bool
    let onMove: (CGPoint, CGPoint) -> Void
    let onFinish: () -> Void
    let onCancel: () -> Void

    final class Marker: UIView {
        var attachmentChanged: (() -> Void)?
        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            attachmentChanged?()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachmentChanged?()
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var configuration: ATHLTHGripReorderRecognizer
        weak var marker: Marker?
        weak var attachedView: UIView?
        private var start: CGPoint = .zero
        private var began = false
        private lazy var recognizer: UILongPressGestureRecognizer = {
            let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
            gesture.minimumPressDuration = 0.22
            gesture.allowableMovement = 10
            gesture.delegate = self
            gesture.cancelsTouchesInView = true
            return gesture
        }()

        init(_ configuration: ATHLTHGripReorderRecognizer) {
            self.configuration = configuration
        }

        func attach() {
            guard let marker, marker.window != nil else { detach(); return }
            var ancestor = marker.superview
            while let view = ancestor, !(view is UIScrollView) {
                ancestor = view.superview
            }
            guard let host = ancestor ?? marker.superview else { return }
            if attachedView !== host {
                detach()
                host.addGestureRecognizer(recognizer)
                attachedView = host
            }
            if recognizer.isEnabled != configuration.enabled {
                recognizer.isEnabled = configuration.enabled
            }
        }

        func detach() {
            if began {
                began = false
                configuration.onCancel()
            }
            attachedView?.removeGestureRecognizer(recognizer)
            attachedView = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldReceive touch: UITouch) -> Bool {
            guard configuration.enabled, let marker else { return false }
            let point = touch.location(in: marker)
            guard configuration.canBegin(point) else { return false }
            start = point
            return true
        }

        @objc private func handle(_ gesture: UILongPressGestureRecognizer) {
            guard let marker else { return }
            switch gesture.state {
            case .began:
                began = true
                configuration.onMove(start, gesture.location(in: marker))
            case .changed:
                if began { configuration.onMove(start, gesture.location(in: marker)) }
            case .ended:
                if began {
                    began = false
                    configuration.onFinish()
                }
            case .cancelled, .failed:
                if began {
                    began = false
                    configuration.onCancel()
                }
            default: break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.backgroundColor = .clear
        context.coordinator.marker = marker
        marker.attachmentChanged = { [weak coordinator = context.coordinator] in
            coordinator?.attach()
        }
        return marker
    }

    func updateUIView(_ uiView: Marker, context: Context) {
        context.coordinator.configuration = self
        context.coordinator.attach()
    }

    static func dismantleUIView(_ uiView: Marker, coordinator: Coordinator) {
        uiView.attachmentChanged = nil
        coordinator.detach()
    }
}
