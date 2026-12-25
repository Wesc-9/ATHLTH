import SwiftUI

/// The one surface for everything that floats over the Explore map: the same
/// glass as the tab bar. Phones without that glass get one frosted surface.
struct ExploreMapSurface<S: InsettableShape>: ViewModifier {
    enum Kind {
        /// Buttons, filters and the search dock.
        case control
        /// Cards with small figures and grey text need a whiter glass.
        case reading

        /// Never zero: the fill also keeps taps between two fields from
        /// reaching the map behind the card.
        func whiteness(hasGlass: Bool) -> Double {
            switch self {
            case .control: hasGlass ? 0.02 : 0.35
            case .reading: hasGlass ? 0.60 : 0.72
            }
        }
    }

    let shape: S
    let kind: Kind
    var stroke: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .background(ATHLTHTheme.card.opacity(kind.whiteness(hasGlass: true)), in: shape)
                .glassEffect(.regular, in: shape)
                .overlay { activeBorder }
        } else {
            content
                .background(ATHLTHTheme.card.opacity(kind.whiteness(hasGlass: false)), in: shape)
                .background {
                    // The shadow belongs to the surface alone. On the whole view
                    // it is also drawn around every field and button inside.
                    shape.fill(.regularMaterial).shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                }
                .overlay {
                    shape.strokeBorder(.white.opacity(0.6), lineWidth: 0.8).allowsHitTesting(false)
                }
                .overlay { activeBorder }
        }
    }

    @ViewBuilder
    private var activeBorder: some View {
        if let stroke {
            shape.strokeBorder(stroke, lineWidth: 1.5).allowsHitTesting(false)
        }
    }
}

/// Fields and circles inside a glass surface. Glass is never put on glass.
enum ExploreMapInnerFill {
    static var field: Color { ATHLTHTheme.primaryText.opacity(0.07) }
    static var selected: Color { ATHLTHTheme.primaryText.opacity(0.11) }
    static var raised: Color { ATHLTHTheme.card.opacity(0.75) }
}

extension View {
    func exploreMapControl(cornerRadius: CGFloat, stroke: Color? = nil) -> some View {
        modifier(ExploreMapSurface(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            kind: .control, stroke: stroke))
    }

    func exploreMapCard() -> some View {
        modifier(ExploreMapSurface(
            shape: RoundedRectangle(cornerRadius: 24, style: .continuous), kind: .reading))
    }

    func exploreMapCapsule() -> some View {
        modifier(ExploreMapSurface(shape: Capsule(), kind: .control))
    }
}

/// The map categories, with the chosen one marked the way the tab bar does it.
struct ExploreMapCategoryBar<Option: Identifiable & Equatable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var marker

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selection = option }
                } label: {
                    Text(title(option))
                        .font(.footnote.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(ExploreMapInnerFill.selected)
                                    .matchedGeometryEffect(id: "selected", in: marker)
                            }
                        }
                        // The whole height of the bar can be tapped.
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .exploreMapCapsule()
        .accessibilityElement(children: .contain)
    }
}
