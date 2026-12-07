import SwiftUI

/// Shared route metrics. Estimates are supplied by the caller; no route
/// data or pace calculation is changed by this view.
struct ATHLTHRouteMetricRibbon: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let kilometers: Double
    let estimatedWalk: String
    let estimatedRun: String

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout {
            metric(
                title: ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                value: kilometers.isFinite && kilometers >= 0
                    ? kilometers.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " km" : "–",
                symbol: "point.topleft.down.to.point.bottomright.curvepath")
            metric(
                title: ATHLTHLocalization.choose(english: "Est. walk", norwegian: "Est. gange"),
                value: estimatedWalk, symbol: "figure.walk")
            metric(
                title: ATHLTHLocalization.choose(english: "Est. run", norwegian: "Est. løping"),
                value: estimatedRun, symbol: "figure.run")
        }
        .padding(12)
        .background(ATHLTHTheme.cardWarm, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }

    private func metric(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
