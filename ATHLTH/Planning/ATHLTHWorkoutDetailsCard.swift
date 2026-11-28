import SwiftUI

/// Shared identity and setup card for Quick Train. Planned sessions can
/// supply their scheduled date; immediate sessions show a compact, read-only
/// start-now label instead of date/time pickers.
struct ATHLTHWorkoutDetailsCard<Details: View>: View {
    let activityTitle: String
    let symbol: String
    var name: Binding<String>? = nil
    var scheduledAt: Binding<Date>? = nil
    var namePlaceholder: String? = nil
    var showsTimingLabel = true
    var editsScheduleInTimingLabel = false
    @State private var showingScheduleEditor = false
    let details: Details

    init(
        activityTitle: String,
        symbol: String,
        name: Binding<String>? = nil,
        scheduledAt: Binding<Date>? = nil,
        namePlaceholder: String? = nil,
        showsTimingLabel: Bool = true,
        editsScheduleInTimingLabel: Bool = false,
        @ViewBuilder details: () -> Details
    ) {
        self.activityTitle = activityTitle
        self.symbol = symbol
        self.name = name
        self.scheduledAt = scheduledAt
        self.namePlaceholder = namePlaceholder
        self.showsTimingLabel = showsTimingLabel
        self.editsScheduleInTimingLabel = editsScheduleInTimingLabel
        self.details = details()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 44, height: 44)
                    .background(
                        ATHLTHTrainDesign.paleGold.opacity(0.45),
                        in: RoundedRectangle(cornerRadius: 13)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(
                        english: "WORKOUT DETAILS", norwegian: "ØKTDETALJER"
                    ))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.8)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    Text(activityTitle)
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                }
                Spacer(minLength: 4)
                if showsTimingLabel {
                    if editsScheduleInTimingLabel, let scheduledAt {
                        Button {
                            showingScheduleEditor = true
                        } label: {
                            HStack(spacing: 5) {
                                timingLabel
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Change date and time", norwegian: "Endre dato og klokkeslett"
                        ))
                        .accessibilityValue(scheduledAt.wrappedValue.formatted(
                            .dateTime.day().month(.abbreviated).hour().minute()
                        ))
                        .popover(isPresented: $showingScheduleEditor) {
                            VStack(alignment: .leading, spacing: 12) {
                                DatePicker(
                                    ATHLTHLocalization.choose(english: "Date", norwegian: "Dato"),
                                    selection: scheduledAt, displayedComponents: .date
                                )
                                DatePicker(
                                    ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                                    selection: scheduledAt, displayedComponents: .hourAndMinute
                                )
                                Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                                    showingScheduleEditor = false
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .datePickerStyle(.compact)
                            .tint(ATHLTHTrainDesign.bronze)
                            .padding(16)
                            .frame(minWidth: 245)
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
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk.opacity(0.90))
                )
                .font(.subheadline.weight(.medium))
                .tint(ATHLTHTrainDesign.bronze)
                .textInputAutocapitalization(.sentences)
                .frame(minHeight: 43)
                .padding(.horizontal, 13)
                .background(ATHLTHPlanDesign.canvas,
                            in: RoundedRectangle(cornerRadius: 12))
            }

            details
        }
        .padding(15)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-shared-workout-details")
    }

    private var timingLabel: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(ATHLTHLocalization.choose(
                english: scheduledAt == nil ? "NOW" : "PLANNED",
                norwegian: scheduledAt == nil ? "NÅ" : "PLANLAGT"
            ))
            .font(.system(size: 9, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            if let scheduledAt {
                Text(scheduledAt.wrappedValue,
                     format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.caption.weight(.semibold))
            } else {
                Text(Date.now, format: .dateTime.hour().minute())
                    .font(.caption.weight(.semibold))
            }
        }
        .foregroundStyle(ATHLTHTrainDesign.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}
