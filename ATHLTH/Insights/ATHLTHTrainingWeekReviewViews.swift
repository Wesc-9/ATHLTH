import SwiftUI

struct ATHLTHTrainingWeekTrend: View {
    let snapshot: ATHLTHTrainingWeekReview.Snapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Training over 12 completed weeks", "Trening siste 12 fullførte uker")).font(.headline)
            let maximum = max(1, snapshot.weeks.map(\.seconds).max() ?? 0)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(snapshot.weeks) { week in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(week.seconds > 0 ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.accentInk.opacity(0.12))
                            .frame(height: max(4, 68 * CGFloat(week.seconds / maximum)))
                        Text(week.start.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.caption2).lineLimit(1).minimumScaleFactor(0.55)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(week.start.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue(ATHLTHWorkoutSummaryEngine.durationText(week.seconds))
                }
            }
            if let change = snapshot.changePercent {
                Text(tr("Last completed week vs. preceding week: ", "Forrige hele uke mot uken før: ") +
                     (change >= 0 ? "+" : "") + change.formatted(.number.precision(.fractionLength(0))) + " %")
                    .font(.subheadline.weight(.medium))
            } else {
                Text(tr("No positive recorded baseline for the preceding week.", "Ingen registrert treningstid i uken før som sammenligningsgrunnlag."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(tr("Training time is not the same as intensity or fitness. A lighter week can be intentional.", "Treningstid er ikke det samme som intensitet eller form. En lettere uke kan være planlagt."))
                .font(.caption).foregroundStyle(.secondary)
            if let last = snapshot.lastCompleted, let prior = snapshot.preceding {
                LabeledContent(tr("Completed sessions", "Fullførte økter"),
                               value: "\(last.workouts) / \(prior.workouts)")
                LabeledContent(tr("Active days", "Aktive dager"),
                               value: "\(last.activeDays) / \(prior.activeDays)")
                Text(tr("Last completed week / preceding week", "Forrige hele uke / uken før"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            LabeledContent(tr("Weeks with activity (last 8)", "Uker med aktivitet (siste 8)"),
                           value: "\(snapshot.weeksWithActivity)/8")
            LabeledContent(tr("Current week · sessions", "Denne uken · økter"), value: snapshot.current.workouts.formatted())
            if let activity = snapshot.current.dominantActivity {
                LabeledContent(tr("Most frequent this week", "Mest trent denne uken"), value: ATHLTHTrainingWeekReview.localizedActivity(activity))
            }
            if let milestone = snapshot.largestMilestone {
                Label(tr("\(milestone) recorded sessions reached", "\(milestone) registrerte økter nådd"), systemImage: "medal")
                    .font(.subheadline.weight(.medium))
            }
            if let next = snapshot.nextMilestone {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(snapshot.recordedWorkoutCount), total: Double(next)).tint(ATHLTHPlanDesign.accentInk)
                    Text(tr("\(snapshot.recordedWorkoutCount) of \(next) recorded sessions", "\(snapshot.recordedWorkoutCount) av \(next) registrerte økter"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
}

/// Lightweight Home entry; computation is explicitly invalidated on account,
/// recordings and calendar-day changes. Details are presented only on tap.
struct ATHLTHHomeTrainingReviewEntry: View {
    @EnvironmentObject private var session: AppSessionStore
    let owner: UUID
    let workouts: [WorkoutSummary]
    let isActive: Bool
    private struct Key: Equatable {
        let owner: UUID
        let workouts: [WorkoutSummary]
        let day: Date
        let active: Bool
    }
    @State private var snapshot: ATHLTHTrainingWeekReview.Snapshot?
    @State private var snapshotOwner: UUID?
    @State private var day = Calendar.current.startOfDay(for: .now)
    var body: some View {
        Group {
            if session.signedIn, session.profile.userID == owner,
               snapshotOwner == owner, let snapshot, snapshot.recordedWorkoutCount > 0 {
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if let last = snapshot.lastCompleted {
                                Text(tr("Last completed week", "Forrige hele uke")).font(.headline)
                                Text(ATHLTHWorkoutSummaryEngine.durationText(last.seconds)).font(.largeTitle.bold().monospacedDigit())
                                Text(tr("\(last.workouts) sessions · \(last.activeDays) active days", "\(last.workouts) økter · \(last.activeDays) aktive dager")).font(.subheadline)
                            }
                            ATHLTHTrainingWeekTrend(snapshot: snapshot)
                        }
                        .padding(18).athlthPlanCard().padding(16)
                    }
                    .background(ATHLTHPlanDesign.canvas)
                    .navigationTitle(tr("Training report", "Treningsrapport"))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.xaxis").font(.title2).foregroundStyle(ATHLTHPlanDesign.accentInk)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Your training report", "Din treningsrapport")).font(.headline)
                            Text(tr("\(snapshot.current.workouts) sessions this week · \(snapshot.weeksWithActivity)/8 active weeks",
                                    "\(snapshot.current.workouts) økter denne uken · \(snapshot.weeksWithActivity)/8 aktive uker"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .padding(14).athlthPlanCard()
                }.buttonStyle(.plain)
            }
        }
        .task(id: Key(owner: owner, workouts: workouts, day: day, active: isActive)) {
            guard isActive, session.signedIn, session.profile.userID == owner, !Task.isCancelled else { return }
            snapshot = ATHLTHTrainingWeekReview.calculate(workouts)
            snapshotOwner = owner
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            day = Calendar.current.startOfDay(for: .now)
        }
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
}
