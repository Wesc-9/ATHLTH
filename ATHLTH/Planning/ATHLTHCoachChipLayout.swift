import SwiftUI

/// A true chip flow, not a compressed three-column grid. Labels retain their
/// natural width and wrap to the next line on small phones and with larger text.
struct ATHLTHCoachChipLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let proposedWidth = proposal.width ?? 350
        let width = proposedWidth.isFinite ? max(proposedWidth, 1) : 350
        let layout = positions(for: subviews, width: width)
        return CGSize(width: width, height: layout.height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        let layout = positions(for: subviews, width: max(bounds.width, 1))
        for (i, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(
                    x: bounds.minX + layout.points[i].x,
                    y: bounds.minY + layout.points[i].y
                ),
                proposal: ProposedViewSize(layout.sizes[i])
            )
        }
    }

    private func positions(
        for subviews: Subviews, width: CGFloat
    ) -> (points: [CGPoint], sizes: [CGSize], height: CGFloat) {
        var points: [CGPoint] = []
        var sizes: [CGSize] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let natural = subview.sizeThatFits(.unspecified)
            // Most Coach chips fit naturally. Reuse that measurement instead
            // of asking SwiftUI to measure every chip again at the same width
            // during each layout pass; only oversized chips need a reflow.
            let size = natural.width > width
                ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
                : natural
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + rowSpacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            sizes.append(size)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (points, sizes, y + rowHeight)
    }
}

struct ATHLTHCoachSelectChip: View {
    let title: String
    let selected: Bool
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(selected ? ATHLTHTheme.featuredText : ATHLTHTheme.primaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(selected ? ATHLTHTheme.primaryAction : ATHLTHTheme.cardWarm, in: Capsule())
            .overlay {
                Capsule().strokeBorder(selected ? Color.clear : ATHLTHTheme.neutralCardOutline, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
