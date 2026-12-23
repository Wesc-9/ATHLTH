import SwiftUI

/// Small text actions in the navigation bar. The system's shared glass cell is
/// far larger than a caption label, so draw a snug capsule instead while the
/// tap target stays 44 points high.
struct ATHLTHCompactToolbarItem<Label: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    var isVisible = true
    @ViewBuilder let label: Label

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: placement) { cell }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { cell }
        }
    }

    @ViewBuilder
    private var cell: some View {
        if isVisible {
            label
                .buttonStyle(.plain)
                .fixedSize()
                .background {
                    Capsule()
                        .fill(ATHLTHPlanDesign.surface)
                        .overlay { Capsule().strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8) }
                        .padding(.vertical, 2)
                }
        }
    }
}
