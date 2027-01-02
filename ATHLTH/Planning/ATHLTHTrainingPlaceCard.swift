import SwiftUI

/// The chosen training place on the workout overview.
/// The trip is a warm-up, not the sport: walking is the route, until the
/// athlete switches that one step to a run.
struct ATHLTHTrainingPlaceCard: View {
    let placeName: String
    let detail: String?
    let hasPlace: Bool
    let walking: Bool
    let warmupAdded: Bool
    let building: Bool
    let choosingOrigin: Bool
    let summary: String?
    let notice: String?
    let onChangePlace: () -> Void
    let onOpenMaps: () -> Void
    let onAddWarmup: () -> Void
    let onStartHere: () -> Void
    let onStartElsewhere: () -> Void
    let onRemoveWarmup: () -> Void
    let onSetWalking: (Bool) -> Void
    let onRemovePlace: () -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 14) {
                header
                if building {
                    ProgressView(tr("Finding the way there…", "Finner veien dit…"))
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                } else if warmupAdded {
                    routePanel
                } else if hasPlace {
                    addWarmup
                    if choosingOrigin { originChoices }
                }
                if let notice, !notice.isEmpty {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(tr("Remove place", "Fjern sted"), action: onRemovePlace)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(minHeight: 32)
            }
        }
        .accessibilityIdentifier("athlth-training-place-line")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: onChangePlace) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 42, height: 42)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("TRAINING PLACE", "TRENINGSSTED"))
                            .font(.caption2.weight(.semibold))
                            .tracking(0.8)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Text(placeName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let detail, !detail.isEmpty {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-inline-training-place")
            if hasPlace {
                Button(action: onOpenMaps) {
                    Image(systemName: "location.north.line.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 42, height: 42)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                        .overlay {
                            Circle().strokeBorder(ATHLTHPlanDesign.outline.opacity(0.7), lineWidth: 0.6)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-training-place-maps")
                .accessibilityLabel(tr("Open in Maps", "Åpne i Kart"))
            }
        }
    }

    private var addWarmup: some View {
        Button(action: onAddWarmup) {
            HStack(spacing: 12) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Walk to the training place", "Gå til treningssted"))
                        .font(.subheadline.weight(.semibold))
                    Text(tr("Add the trip as warm-up", "Legg turen inn som oppvarming"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 8)
                Image(systemName: "plus")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(ATHLTHPlanDesign.selectedSurface.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-training-place-warmup")
    }

    private var originChoices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Where do you start?", "Hvor starter du?"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            HStack(spacing: 8) {
                originButton(tr("Where I am now", "Der jeg er nå"), symbol: "location.fill", action: onStartHere)
                originButton(tr("Another place", "Et annet sted"), symbol: "mappin", action: onStartElsewhere)
            }
        }
    }

    private func originButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(.white.opacity(0.72), in: Capsule())
                .overlay { Capsule().strokeBorder(ATHLTHPlanDesign.outline.opacity(0.8), lineWidth: 0.6) }
        }
        .buttonStyle(.plain)
    }

    private var routePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: walking ? "figure.walk" : "figure.run")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHTripWarmup.title(walking: walking, norwegian: ATHLTHLocalization.isNorwegian))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(summary ?? tr("Warm-up. It does not change the workout.", "Oppvarming. Den endrer ikke økten."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 8)
                Button(action: onRemoveWarmup) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Remove the warm-up", "Fjern oppvarmingen"))
            }
            HStack(spacing: 8) {
                travelChoice(title: tr("Walk", "Gå"), symbol: "figure.walk", selected: walking, identifier: "athlth-training-place-walk") {
                    onSetWalking(true)
                }
                travelChoice(title: tr("Run", "Løp"), symbol: "figure.run", selected: !walking, identifier: "athlth-training-place-run") {
                    onSetWalking(false)
                }
            }
        }
        .padding(12)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func travelChoice(title: String, symbol: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selected ? Color.white.opacity(0.9) : Color.clear, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(
                        selected ? ATHLTHPlanDesign.accentInk.opacity(0.45) : ATHLTHPlanDesign.outline.opacity(0.7),
                        lineWidth: selected ? 1 : 0.6
                    )
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
