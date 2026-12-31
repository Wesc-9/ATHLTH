import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

enum ATHLTHClubSessionCopy {
    /// The same clock time some days later, also when summer time begins or ends.
    static func moved(_ date: Date, days: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date.addingTimeInterval(Double(days) * 86_400)
    }

    /// Everything but the repeat, which already makes its own sessions.
    static func options(_ event: CommunityGroupEventRecord, start: Date) -> CommunityGroupEventAdvancedOptions {
        let shift = start.timeIntervalSince(event.startsAt)
        var options = CommunityGroupEventAdvancedOptions()
        options.organizerKind = event.organizerKind
        options.capacity = event.capacity
        options.rsvpDeadline = event.rsvpDeadline?.addingTimeInterval(shift)
        options.endsAt = event.endsAt?.addingTimeInterval(shift)
        options.meetingLatitude = event.meetingLatitude
        options.meetingLongitude = event.meetingLongitude
        return options
    }
}

/// Copies the sessions of one week to another. Nothing is made before the button.
struct ATHLTHClubCopyWeekView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @EnvironmentObject private var groups: CommunityGroupStore
    let group: CommunityGroupRecord
    let weekStart: Date
    let sessions: [CommunityGroupEventRecord]

    @State private var weeksAhead = 1
    @State private var left: Set<UUID> = []
    @State private var done: Set<UUID> = []
    @State private var saving = false
    @State private var message: String?

    private var theme: CommunityClubTheme { group.clubTheme }

    private func start(_ event: CommunityGroupEventRecord) -> Date {
        ATHLTHClubSessionCopy.moved(event.startsAt, days: weeksAhead * 7)
    }
    private func problem(_ event: CommunityGroupEventRecord) -> String? {
        if event.repeatRule == "weekly" { return tr("Repeats already", "Gjentas allerede") }
        if start(event) <= Date() { return tr("In the past", "Tilbake i tid") }
        return nil
    }
    private var chosen: [CommunityGroupEventRecord] {
        sessions.filter { problem($0) == nil && !left.contains($0.id) && !done.contains($0.id) }
    }

    private func weekText(_ ahead: Int) -> String {
        let first = ATHLTHClubSessionCopy.moved(weekStart, days: ahead * 7)
        let last = ATHLTHClubSessionCopy.moved(first, days: 6)
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(locale)
        return first.formatted(style) + " – " + last.formatted(style)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ATHLTHClubMenuRow(title: tr("Copy to", "Kopier til"), value: weekText(weeksAhead)) {
                        Picker("", selection: $weeksAhead) {
                            ForEach(1...12, id: \.self) { Text(weekText($0)).tag($0) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .athlthPlanCard(radius: 24)
                    .disabled(!done.isEmpty)
                    VStack(spacing: 0) {
                        ForEach(sessions) { event in
                            row(event)
                            if event.id != sessions.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 16)
                    .athlthPlanCard(radius: 24)
                    Text(tr("Members are told about each new session.", "Medlemmene får beskjed om hver ny økt."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    if let message { Text(message).font(.caption).foregroundStyle(.red) }
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .disabled(saving)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Copy the week", "Kopier uken"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(done.isEmpty ? tr("Cancel", "Avbryt") : tr("Close", "Lukk")) { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ATHLTHClubFormButton(title: saving ? tr("Copying…", "Kopierer…") : tr("Copy \(chosen.count)", "Kopier \(chosen.count)"),
                                         theme: theme, isEnabled: !chosen.isEmpty && !saving, action: copy)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func row(_ event: CommunityGroupEventRecord) -> some View {
        let issue = problem(event)
        let copied = done.contains(event.id)
        let isOn = issue == nil && !left.contains(event.id)
        return Button {
            if left.contains(event.id) { left.remove(event.id) } else { left.insert(event.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: ATHLTHClubSessionPolicy.activitySymbol(event.activityType))
                    .foregroundStyle(theme.emerald)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(copied ? tr("Copied", "Kopiert") : issue
                         ?? start(event).formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute().locale(locale)))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? theme.emerald : ATHLTHPlanDesign.secondaryInk)
                    .opacity(issue == nil ? 1 : 0)
            }
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(issue != nil || copied)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func copy() {
        let list = chosen
        guard !saving, !list.isEmpty else { return }
        saving = true
        message = nil
        Task {
            var failed = 0
            for event in list {
                let begins = start(event)
                let made = await groups.createEvent(
                    groupID: group.id, title: event.title, summary: event.summary, activityType: event.activityType,
                    startsAt: begins, meetingName: event.meetingName, imageReference: event.imageURL,
                    activityConfiguration: event.activityConfiguration,
                    advancedOptions: ATHLTHClubSessionCopy.options(event, start: begins))
                if made { done.insert(event.id) } else { failed += 1 }
            }
            saving = false
            if failed == 0 {
                dismiss()
            } else {
                message = tr("\(failed) sessions were not copied. Try again.", "\(failed) økter ble ikke kopiert. Prøv igjen.")
            }
        }
    }
}
