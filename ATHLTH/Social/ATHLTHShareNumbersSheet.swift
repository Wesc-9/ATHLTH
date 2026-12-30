import SwiftUI

/// Which numbers are written on the picture. A page of its own and not a menu:
/// iOS builds an open menu again, from the top, each time anything behind it
/// changes. This list stays where the finger left it.
struct ATHLTHShareNumbersSheet: View {
    let payload: ATHLTHWorkoutSharePayload
    let limit: Int
    @Binding var selected: Set<ATHLTHWorkoutSharePayload.Field>
    /// Nil when the picture cannot show the muscle groups.
    let muscles: Binding<Bool>?
    @Environment(\.dismiss) private var dismiss

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    /// One more, or one less. Nothing is replaced when the picture is full.
    static func toggled(_ field: ATHLTHWorkoutSharePayload.Field, in selected: Set<ATHLTHWorkoutSharePayload.Field>,
                        limit: Int) -> Set<ATHLTHWorkoutSharePayload.Field> {
        var next = selected
        if next.contains(field) { next.remove(field) } else if next.count < limit { next.insert(field) }
        return next
    }

    var body: some View {
        let available = ATHLTHWorkoutSharePayload.Field.allCases.filter { payload.metrics[$0] != nil }
        let numbers = available.filter { !$0.isOptionalHealthData && !$0.isContext }
        let personal = available.filter { $0.isOptionalHealthData || $0.isContext }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    group(tr("Numbers", "Nøkkeltall"), numbers)
                    group(tr("Personal, only if you want", "Personlig, bare hvis du vil"), personal)
                    if let muscles {
                        Toggle(tr("Muscle groups", "Muskelgrupper"), isOn: muscles)
                            .font(.body)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .tint(ATHLTHWorkoutShareInk.midnight.color)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 54)
                            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    if selected.count >= limit {
                        Text(tr("There is room for \(limit). Remove one to add another.",
                                "Det er plass til \(limit). Ta bort ett for å legge til et annet."))
                            .font(.footnote)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .padding(16)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Statistics and numbers", "Statistikk og nøkkeltall"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if selected != payload.defaultFields {
                        Button(tr("Reset", "Nullstill")) { selected = payload.defaultFields }
                            .accessibilityHint(tr("Use standard selection", "Bruk standardvalg"))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: selected)
    }

    @ViewBuilder
    private func group(_ title: String, _ fields: [ATHLTHWorkoutSharePayload.Field]) -> some View {
        if !fields.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(fields) { field in
                        row(field)
                        if field != fields.last { Divider().padding(.leading, 16) }
                    }
                }
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private func row(_ field: ATHLTHWorkoutSharePayload.Field) -> some View {
        let isOn = selected.contains(field)
        let full = !isOn && selected.count >= limit
        return Button { selected = Self.toggled(field, in: selected, limit: limit) } label: {
            HStack(spacing: 12) {
                Text(field.title)
                    .font(.body)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 8)
                Text(payload.text(field))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? ATHLTHWorkoutShareInk.midnight.color : ATHLTHPlanDesign.ink.opacity(0.22))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(full)
        .opacity(full ? 0.45 : 1)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("athlth-share-number-" + field.rawValue)
    }
}
