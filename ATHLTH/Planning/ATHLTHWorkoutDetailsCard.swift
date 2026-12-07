import SwiftUI

/// Shared identity and setup card for Quick Train. Planned sessions can
/// supply their scheduled date; immediate sessions show a compact, read-only
/// start-now label instead of date/time pickers.
struct ATHLTHWorkoutDetailsCard<Details: View>: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let activityTitle: String
    let symbol: String
    var name: Binding<String>? = nil
    var scheduledAt: Binding<Date>? = nil
    var namePlaceholder: String? = nil
    var showsTimingLabel = true
    var scheduleEditable = false
    var dateSelectionLocked = false
    @State private var editingSchedule = false
    let details: Details

    init(
        activityTitle: String,
        symbol: String,
        name: Binding<String>? = nil,
        scheduledAt: Binding<Date>? = nil,
        namePlaceholder: String? = nil,
        showsTimingLabel: Bool = true,
        scheduleEditable: Bool = false,
        dateSelectionLocked: Bool = false,
        @ViewBuilder details: () -> Details
    ) {
        self.activityTitle = activityTitle
        self.symbol = symbol
        self.name = name
        self.scheduledAt = scheduledAt
        self.namePlaceholder = namePlaceholder
        self.showsTimingLabel = showsTimingLabel
        self.scheduleEditable = scheduleEditable
        self.dateSelectionLocked = dateSelectionLocked
        self.details = details()
    }

    private var timingLabel: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(ATHLTHLocalization.choose(
                english: scheduledAt == nil ? "NOW" : "PLANNED",
                norwegian: scheduledAt == nil ? "NÅ" : "PLANLAGT"
            ))
            .font(.system(size: 9, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(scheduledAt?.wrappedValue ?? Date.now,
                 format: .dateTime.day().month(.abbreviated).hour().minute())
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 9))
        VStack(alignment: .leading, spacing: 14) {
            layout {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .background(
                        ATHLTHTheme.planPaleGold,
                        in: RoundedRectangle(cornerRadius: 13)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(
                        english: "WORKOUT DETAILS", norwegian: "ØKTDETALJER"
                    ))
                    .font(.caption2.weight(.semibold))
                    .tracking(1.8)
                    .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHPlanDesign.secondaryInk)
                    Text(activityTitle)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsTimingLabel {
                    if scheduleEditable, let scheduledAt {
                        Button {
                            editingSchedule = true
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "calendar")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHTheme.planGoldInk)
                                timingLabel
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(ATHLTHTheme.planGoldInk)
                            }
                            .padding(.horizontal, 9)
                            .frame(minHeight: 44)
                            .background(ATHLTHTheme.planPaleGold.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(ATHLTHTheme.planGoldRule, lineWidth: 0.7)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Edit planned date and time", norwegian: "Endre planlagt dato og tid"))
                        .accessibilityValue(scheduledAt.wrappedValue.formatted(.dateTime.day().month().hour().minute()))
                        .accessibilityIdentifier(dateSelectionLocked ? "athlth-focused-workout-start-time" : "athlth-workout-edit-schedule")
                        .popover(isPresented: $editingSchedule, arrowEdge: .top) {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(ATHLTHLocalization.choose(english: "Planned start", norwegian: "Planlagt start"))
                                    .font(.headline)
                                if !dateSelectionLocked {
                                    DatePicker(
                                        ATHLTHLocalization.choose(english: "Date", norwegian: "Dato"),
                                        selection: scheduledAt, displayedComponents: .date
                                    )
                                    .datePickerStyle(.graphical)
                                }
                                DatePicker(
                                    ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                                    selection: scheduledAt, displayedComponents: .hourAndMinute
                                )
                                .datePickerStyle(.compact)
                                Button {
                                    editingSchedule = false
                                } label: {
                                    Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHTheme.featuredText)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(18)
                            .frame(idealWidth: 310)
                            .background(ATHLTHAdvancedWorkoutPalette.canvas)
                            .tint(ATHLTHTheme.planGoldInk)
                            .presentationCompactAdaptation(.popover)
                        }
                    } else {
                        timingLabel
                    }
                }
            }

            if let name {
                TextField(
                    "", text: name,
                    prompt: Text(namePlaceholder ?? ATHLTHLocalization.choose(
                        english: "Workout name (optional)",
                        norwegian: "Øktnavn (valgfritt)"
                    ))
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk).opacity(0.90))
                )
                .font(.subheadline.weight(.medium))
                .tint((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze))
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout name", norwegian: "Øktnavn"))
                .frame(minHeight: 44)
                .padding(.horizontal, 13)
                .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas),
                            in: RoundedRectangle(cornerRadius: 12))
            }

            details
        }
        .padding(15)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-shared-workout-details")
    }
}
