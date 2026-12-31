import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

enum ATHLTHClubSessionResultText {
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        let hours = minutes / 60
        guard hours > 0 else { return "\(minutes) min" }
        return tr("\(hours) h \(minutes % 60) min", "\(hours) t \(minutes % 60) min")
    }

    static func distance(_ meters: Double) -> String {
        (meters / 1_000).formatted(.number.precision(.fractionLength(0...1))) + " km"
    }

    static func weight(_ kilograms: Double) -> String {
        kilograms.formatted(.number.precision(.fractionLength(0))) + " kg"
    }

    /// Only what was measured. Nothing is shown as zero.
    static func parts(seconds: Double?, meters: Double?, kilograms: Double?) -> [String] {
        var parts: [String] = []
        if let seconds, seconds >= 60 { parts.append(duration(seconds)) }
        if let meters, meters >= 50 { parts.append(distance(meters)) }
        if let kilograms, kilograms >= 1 { parts.append(weight(kilograms)) }
        return parts
    }

    static func summary(title: String, day: Date, came: Int, results: ATHLTHClubSessionResults?) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide)
            .locale(Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_GB")))
        var lines = [title + " · " + date,
                     came == 1 ? tr("1 person came.", "1 møtte opp.") : tr("\(came) people came.", "\(came) møtte opp.")]
        if let results {
            let measured = parts(seconds: results.seconds, meters: results.meters, kilograms: results.kilograms)
            if results.people > 1 && !measured.isEmpty {
                lines.append(tr("Together: ", "Til sammen: ") + measured.joined(separator: " · ") + ".")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// What the group did, once the session has started.
struct ATHLTHClubSessionResultsCard: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @ObservedObject var model: ATHLTHClubAttendanceModel

    let group: CommunityGroupRecord
    let event: CommunityGroupEventRecord
    let start: Date

    @State private var sharing = false

    private var ended: Bool { event.occurrenceEnd(for: start) < Date() }
    private var canShare: Bool { ended && !model.rows.isEmpty && groups.canPublishUpdates(group) }

    var body: some View {
        let results = model.results
        let totals = results.map {
            ATHLTHClubSessionResultText.parts(seconds: $0.seconds, meters: $0.meters, kilograms: $0.kilograms)
        } ?? []
        if event.status != "cancelled" && (canShare || !totals.isEmpty) {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("What you did", "Dette gjorde dere"))
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                if let results, !totals.isEmpty {
                    HStack(alignment: .top, spacing: 18) {
                        number("\(model.rows.count)", tr("came", "møtte opp"))
                        if results.seconds >= 60 {
                            number(ATHLTHClubSessionResultText.duration(results.seconds), tr("time", "tid"))
                        }
                        if results.meters >= 50 {
                            number(ATHLTHClubSessionResultText.distance(results.meters), tr("distance", "distanse"))
                        }
                        if results.kilograms >= 1 {
                            number(ATHLTHClubSessionResultText.weight(results.kilograms), tr("volume", "volum"))
                        }
                    }
                    Text(tr("Added up from \(results.people) people who saved the workout in ATHLTH.",
                            "Lagt sammen fra \(results.people) deltakere som har lagret økten i ATHLTH."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    if !results.rows.isEmpty {
                        Divider()
                        ForEach(results.rows) { row(for: $0) }
                    }
                    Text(tr("Others are shown by name only when they share their records with the club.",
                            "Andre vises med navn bare når de deler rekordene sine med klubben."))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                } else {
                    Text(tr("Time and distance appear when those who came have saved their workout.",
                            "Tid og distanse vises når de som kom har lagret økten sin."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if canShare {
                    Button { sharing = true } label: {
                        Label(tr("Post a summary in the club", "Legg ut oppsummering i klubben"), systemImage: "text.bubble")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(group.clubTheme.emerald)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(group.clubTheme.emerald.opacity(0.12), in: .rect(cornerRadius: 15))
                            .contentShape(.rect(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard(radius: 24)
            .sheet(isPresented: $sharing) {
                ATHLTHClubSessionSummarySheet(
                    group: group,
                    suggestion: ATHLTHClubSessionResultText.summary(
                        title: event.title, day: start, came: model.rows.count, results: results))
            }
        }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(label).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(for person: ATHLTHClubSessionResults.Row) -> some View {
        HStack(spacing: 12) {
            if let profile = groups.profileCard(for: person.user_id) {
                CommunityGroupProfileAvatar(profile: profile, size: 32)
            }
            Text(groups.profileCard(for: person.user_id)?.resolvedName ?? tr("Member", "Medlem"))
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer(minLength: 4)
            Text(ATHLTHClubSessionResultText.parts(seconds: person.seconds, meters: person.meters,
                                                   kilograms: person.kilograms).joined(separator: " · "))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 40)
    }
}

/// Nothing is posted before the coach has read it and pressed the button.
private struct ATHLTHClubSessionSummarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    let group: CommunityGroupRecord
    @State private var text: String
    @State private var posting = false
    @State private var failed = false

    init(group: CommunityGroupRecord, suggestion: String) {
        self.group = group
        _text = State(initialValue: suggestion)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .font(.body)
                    .padding(12)
                    .frame(minHeight: 180)
                    .athlthPlanCard(radius: 20)
                Text(failed ? tr("Could not post it. Try again.", "Kunne ikke legge det ut. Prøv igjen.")
                     : tr("Posted in \(group.name) under your own name.", "Legges ut i \(group.name) under ditt eget navn."))
                    .font(.caption)
                    .foregroundStyle(failed ? Color.red : ATHLTHPlanDesign.secondaryInk)
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Summary", "Oppsummering"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }.disabled(posting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ATHLTHClubFormButton(
                        title: posting ? tr("Posting…", "Legger ut…") : tr("Post", "Legg ut"), theme: group.clubTheme,
                        isEnabled: !posting && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, action: post)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(posting)
    }

    private func post() {
        guard !posting else { return }
        posting = true
        failed = false
        Task {
            let posted = await groups.postAnnouncement(groupID: group.id, body: text)
            posting = false
            if posted { dismiss() } else { failed = true }
        }
    }
}
