import SwiftUI

/// A small grid where every card is ready before scrolling begins. A lazy
/// grid builds the next row in the middle of the scroll, which stutters.
/// Only for a handful of cards; long lists should stay lazy.
struct ATHLTHEvenGrid: Layout {
    var minimumWidth: CGFloat
    var spacing: CGFloat = 9

    static func columns(width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> Int {
        guard width.isFinite, width > 0, minimum > 0 else { return 1 }
        return max(1, Int((width + spacing) / (minimum + spacing)))
    }

    private struct Plan {
        var columns: Int
        var cellWidth: CGFloat
        var rowHeights: [CGFloat]
    }

    private func plan(width: CGFloat, subviews: Subviews) -> Plan {
        let columns = Self.columns(width: width, minimum: minimumWidth, spacing: spacing)
        let cellWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        var heights: [CGFloat] = []
        for (index, subview) in subviews.enumerated() {
            let height = subview.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
            if index % columns == 0 { heights.append(height) }
            else { heights[heights.count - 1] = max(heights[heights.count - 1], height) }
        }
        return Plan(columns: columns, cellWidth: cellWidth, rowHeights: heights)
    }

    private func resolvedWidth(_ proposal: ProposedViewSize) -> CGFloat {
        guard let width = proposal.width, width.isFinite else { return minimumWidth * 2 + spacing }
        return width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = resolvedWidth(proposal)
        let heights = plan(width: width, subviews: subviews).rowHeights
        let gaps = spacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: width, height: heights.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = self.plan(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (row, height) in plan.rowHeights.enumerated() {
            for column in 0..<plan.columns {
                let index = row * plan.columns + column
                guard index < subviews.count else { return }
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (plan.cellWidth + spacing), y: y),
                    proposal: ProposedViewSize(width: plan.cellWidth, height: height))
            }
            y += height + spacing
        }
    }
}
