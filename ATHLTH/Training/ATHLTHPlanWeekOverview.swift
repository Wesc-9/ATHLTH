import SwiftUI

/// Stable seven-day Plan presentation. Navigation state and completion
/// evidence remain owned by the active Train Plan workspace.
struct ATHLTHPlanWeekOverview: View {
    let week: TrainingPlanWeek
    let plan: TrainingPlan
    let weekday: (Int) -> String
    let planDayDate: (Int) -> Date
    let isCompleted: (PlannedSession) -> Bool
    let onSelectDay: (UUID) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.champagne.rawValue

    private var graphite: Color { ATHLTHTrainDesign.ink }
    private var secondaryInk: Color { ATHLTHTrainDesign.secondary }
    private var warmGold: Color { ATHLTHTrainDesign.bronze }

    private func localized(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func workoutSubtitle(_ workout: PlannedSession) -> String {
        guard let minutes = workout.durationMinutes else { return workout.kind.title }
        return workout.kind.title + " · " + String(minutes) + " min"
    }

    var body: some View {
        let _ = appearanceTheme
        let days = week.days.sorted(by: { $0.dayIndex < $1.dayIndex })
        let headerLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 12) {
            headerLayout {
                Text(localized("Week overview", "Ukeoversikt"))
                    .font(ATHLTHTrainDesign.cardTitle)
                    .foregroundStyle(graphite)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(plan.builderProfile?.mode == .advanced
                     ? localized("Advanced plan", "Avansert plan")
                     : localized("Simple plan", "Enkel plan"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(secondaryInk)
            }
            VStack(spacing: 0) {
                ForEach(days) { day in
                    let workouts = day.sessions.filter { !$0.isExplicitRestDay }
                    let dayLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                    Button {
                        onSelectDay(day.id)
                    } label: {
                        HStack(alignment: .center, spacing: 10) {
                            dayLayout {
                                dateLabel(index: day.dayIndex)
                                VStack(alignment: .leading, spacing: 9) {
                                    if workouts.isEmpty {
                                        Label(
                                            day.sessions.contains(where: \.isExplicitRestDay)
                                                ? localized("Rest and recovery", "Hvile og restitusjon")
                                                : localized("No workout planned", "Ingen økt planlagt"),
                                            systemImage: "leaf"
                                        )
                                        .font(.subheadline)
                                        .foregroundStyle(secondaryInk)
                                    } else {
                                        ForEach(workouts) { workout in
                                            workoutRow(workout)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(secondaryInk)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(localized("Open day details", "Åpne dagsdetaljer"))
                    if day.id != days.last?.id {
                        Divider().accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(16)
        .athlthPremiumSurface()
    }

    private func dateLabel(index: Int) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
            : AnyLayout(VStackLayout(alignment: .center, spacing: 3))
        return layout {
            Text(weekday(index))
                .font(.caption.weight(.semibold))
            Text(planDayDate(index).formatted(.dateTime.day()))
                .font(.system(.title3, design: .serif, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(graphite)
        .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(planDayDate(index).formatted(date: .complete, time: .omitted))
    }

    private func workoutRow(_ workout: PlannedSession) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: workout.kind.systemImage)
                .foregroundStyle(warmGold)
                .frame(minWidth: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(workout.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(graphite)
                    .fixedSize(horizontal: false, vertical: true)
                Text(workoutSubtitle(workout))
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                if isCompleted(workout) {
                    Label(localized("Completed", "Fullført"), systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(warmGold)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
