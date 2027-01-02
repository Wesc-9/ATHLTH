import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// Today on the club plan: who finished, and this member's own skip or move.
struct ATHLTHClubPlanDayBar: View {
    let plan: ATHLTHClubTrainingPlan
    let group: CommunityGroupRecord
    let theme: CommunityClubTheme
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @State private var source: TrainingPlan?
    @State private var progress: [ATHLTHClubPlanProgress] = []
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let today = sessionOn(Date()) {
                Text(today.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if host(today.id) == nil {
                    Text(tr("Activate the plan to move or skip a day.",
                            "Aktiver planen for å flytte eller hoppe over en dag."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                } else {
                    Button { Task { await skip(today) } } label: {
                        Label(tr("Skip today's workout", "Hopp over dagens økt"), systemImage: "forward.end")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    if let yesterday = sessionOn(Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()),
                       !finished(yesterday.id), host(yesterday.id) != nil {
                        Button { Task { await moveYesterday(yesterday) } } label: {
                            Label(tr("Move yesterday's workout to today", "Flytt gårsdagens økt til i dag"),
                                  systemImage: "arrow.right")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
                roster(today.id)
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .task(id: plan.item.id) { await load() }
    }

    private func load() async {
        guard plan.start != nil else { return }
        if let content = try? await ATHLTHClubTrainingPlanModel.content(plan.item) {
            switch content {
            case .own(var own):
                if own.startDate == nil { own.startDate = plan.start }
                source = own
            case .catalog(let entry):
                if var built = session.catalogPlan(entry, startDate: plan.start ?? Date(),
                                                   exerciseLibrary: exerciseLibrary.allExercises) {
                    built = ATHLTHClubPlanSeparation.stabilized(built, catalogID: plan.item.catalog_id)
                    source = built
                }
            }
        }
        do {
            progress = try await ATHLTHClubTrainingPlanModel.progress(groupID: group.id, itemID: plan.item.id)
        } catch {
            note = tr("The completion list is not available yet.",
                      "Fullført-listen er ikke tilgjengelig ennå.")
            progress = []
        }
        if let today = sessionOn(Date()), session.signedIn, host(today.id) != nil,
           !progress.contains(where: { $0.user_id == session.profile.userID && $0.status == "following" }) {
            try? await ATHLTHClubTrainingPlanModel.setProgress(
                groupID: group.id, itemID: plan.item.id, sessionID: plan.item.id,
                status: "following", movedTo: nil)
            if let fresh = try? await ATHLTHClubTrainingPlanModel.progress(groupID: group.id, itemID: plan.item.id) {
                progress = fresh
            }
        }
        if let today = sessionOn(Date()), finished(today.id), session.signedIn {
            try? await ATHLTHClubTrainingPlanModel.setProgress(
                groupID: group.id, itemID: plan.item.id, sessionID: today.id, status: "done", movedTo: nil)
            if let fresh = try? await ATHLTHClubTrainingPlanModel.progress(groupID: group.id, itemID: plan.item.id) {
                progress = fresh
            }
        }
    }

    private func sessionOn(_ day: Date) -> PlannedSession? {
        guard let source, let start = source.startDate ?? plan.start else { return nil }
        let calendar = Calendar.current
        for (weekIndex, week) in source.weeks.enumerated() {
            for item in week.days {
                let offset = weekIndex * 7 + max(item.dayIndex - 1, 0)
                guard let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: start)),
                      calendar.isDate(date, inSameDayAs: day),
                      let workout = item.sessions.first(where: { !$0.isExplicitRestDay }) else { continue }
                return workout
            }
        }
        return nil
    }

    private func host(_ sessionID: UUID) -> UUID? {
        session.trainingPlans.first { candidate in
            candidate.weeks.contains { week in
                week.days.contains { day in day.sessions.contains { $0.id == sessionID } }
            }
        }?.id
    }

    private func finished(_ sessionID: UUID) -> Bool {
        if progress.contains(where: {
            $0.session_id == sessionID && $0.user_id == session.profile.userID && $0.status == "done"
        }) { return true }
        guard let planID = host(sessionID) else { return false }
        return session.isPlanSessionManuallyCompleted(planID: planID, sessionID: sessionID)
            || session.linkedHealthWorkoutID(planID: planID, sessionID: sessionID) != nil
    }

    private func skip(_ workout: PlannedSession) async {
        guard let planID = host(workout.id) else { return }
        session.setPlanSessionSkipped(planID: planID, sessionID: workout.id, skipped: true)
        try? await ATHLTHClubTrainingPlanModel.setProgress(
            groupID: group.id, itemID: plan.item.id, sessionID: workout.id, status: "skipped", movedTo: nil)
        note = tr("Today's workout is skipped for you. The club plan is unchanged.",
                  "Dagens økt er hoppet over for deg. Klubbens plan er uendret.")
        progress = (try? await ATHLTHClubTrainingPlanModel.progress(groupID: group.id, itemID: plan.item.id)) ?? progress
    }

    private func moveYesterday(_ workout: PlannedSession) async {
        guard let planID = host(workout.id) else { return }
        guard session.movePlanSession(planID: planID, sessionID: workout.id, to: Date()) else {
            note = tr("The workout could not be moved.", "Økten kunne ikke flyttes.")
            return
        }
        try? await ATHLTHClubTrainingPlanModel.setProgress(
            groupID: group.id, itemID: plan.item.id, sessionID: workout.id, status: "moved", movedTo: Date())
        note = tr("Yesterday's workout is on today for you.", "Gårsdagens økt ligger på i dag for deg.")
        progress = (try? await ATHLTHClubTrainingPlanModel.progress(groupID: group.id, itemID: plan.item.id)) ?? progress
    }

    private func roster(_ sessionID: UUID) -> some View {
        let joined = Set(progress.map(\.user_id))
        let members = groups.members(in: group.id).filter { joined.contains($0.userID) }
        let done = Set(progress.filter { $0.session_id == sessionID && $0.status == "done" }.map(\.user_id))
        let skipped = Set(progress.filter { $0.session_id == sessionID && $0.status == "skipped" }.map(\.user_id))
        let finishedMembers = members.filter {
            done.contains($0.userID) || ($0.userID == session.profile.userID && finished(sessionID))
        }
        let skippedMembers = members.filter { member in
            skipped.contains(member.userID) && !finishedMembers.contains { $0.userID == member.userID }
        }
        let waiting = members.filter { member in
            !finishedMembers.contains { $0.userID == member.userID }
                && !skippedMembers.contains { $0.userID == member.userID }
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text(tr("Completed", "Fullført"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.emerald)
            Text(line(finishedMembers, empty: tr("Nobody yet", "Ingen ennå")))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(tr("Skipped", "Hoppet over"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(line(skippedMembers, empty: tr("Nobody", "Ingen")))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(tr("Not completed", "Ikke gjennomført"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(line(waiting, empty: tr("Everyone is done", "Alle er ferdige")))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.ink)
        }
    }

    private func line(_ members: [CommunityGroupMemberRecord], empty: String) -> String {
        members.isEmpty ? empty : members.map { name($0.userID) }.joined(separator: ", ")
    }

    private func name(_ id: UUID) -> String {
        groups.profileCard(for: id)?.resolvedName ?? tr("Member", "Medlem")
    }
}
