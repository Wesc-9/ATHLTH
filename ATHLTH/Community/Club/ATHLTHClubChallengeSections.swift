import SwiftUI

// The parts of «Utfordre en klubb» that hold pictures, calendars and lists.
// Each compares its own values, so news about clubs and members elsewhere in
// the app does not draw them again while someone scrolls.

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

enum ATHLTHClubDateText {
    static var locale: Locale { Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_GB") }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(locale))
    }

    static func moment(_ date: Date) -> String { day(date) + " " + time(date) }

    /// «1 dag», «2 uker» or «5 timer».
    static func length(from start: Date, to end: Date) -> String {
        let hours = Int((end.timeIntervalSince(start) / 3_600).rounded())
        // A change to or from summer time moves the end by an hour.
        let days = Int((Double(hours) / 24).rounded())
        guard days >= 1, abs(hours - days * 24) <= 1 else {
            if hours < 48 { return hours == 1 ? tr("1 hour", "1 time") : tr("\(hours) hours", "\(hours) timer") }
            return tr("about \(days) days", "ca. \(days) dager")
        }
        if days % 7 == 0 {
            let weeks = days / 7
            return weeks == 1 ? tr("1 week", "1 uke") : tr("\(weeks) weeks", "\(weeks) uker")
        }
        return days == 1 ? tr("1 day", "1 dag") : tr("\(days) days", "\(days) dager")
    }
}

// MARK: - Cover

/// The name of the match, and the two clubs below it.
struct ATHLTHClubChallengeCover: View, Equatable {
    struct Club: Equatable, Identifiable, Sendable {
        let id: UUID
        let name: String
        let imageURL: String?
        let themeKey: String?
    }

    let title: String
    let suggestedTitle: String
    let own: Club?
    /// More than one when the club can be changed here.
    let ownChoices: [Club]
    let opponent: Club?
    let onTitle: (String) -> Void
    let onOwn: (UUID) -> Void
    let onOpponent: () -> Void

    @State private var text: String

    init(title: String, suggestedTitle: String, own: Club?, ownChoices: [Club], opponent: Club?,
         onTitle: @escaping (String) -> Void, onOwn: @escaping (UUID) -> Void, onOpponent: @escaping () -> Void) {
        self.title = title
        self.suggestedTitle = suggestedTitle
        self.own = own
        self.ownChoices = ownChoices
        self.opponent = opponent
        self.onTitle = onTitle
        self.onOwn = onOwn
        self.onOpponent = onOpponent
        _text = State(initialValue: title)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.suggestedTitle == rhs.suggestedTitle && lhs.own == rhs.own
            && lhs.ownChoices == rhs.ownChoices && lhs.opponent == rhs.opponent
    }

    private var theme: CommunityClubTheme { .midnight }

    var body: some View {
        VStack(spacing: 18) {
            nameField
            HStack(alignment: .top, spacing: 8) {
                ownSide
                Text(tr("vs", "mot"))
                    .font(.system(.title, design: .serif).weight(.semibold))
                    .foregroundStyle(theme.highlight)
                    .padding(.top, 20)
                    .accessibilityHidden(true)
                Button(action: onOpponent) {
                    side(opponent, placeholder: tr("Opponent", "Motstander"),
                         action: opponent == nil ? tr("Choose club", "Velg klubb") : tr("Change", "Bytt"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-club-challenge-opponent")
            }
            Text(opponent == nil
                 ? tr("Who do you want to meet?", "Hvem vil dere møte?")
                 : tr("The match starts when both clubs have said yes.", "Det blir oppgjør når begge klubbene har sagt ja."))
                .font(.footnote)
                .foregroundStyle(theme.cardSecondaryInk)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(ATHLTHClubCover.gradient)
                .shadow(color: theme.forest.opacity(0.20), radius: 14, y: 7)
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("NAME OF THE MATCH", "NAVN PÅ OPPGJØRET"))
                .font(.caption2.weight(.semibold))
                .tracking(1.6)
                .foregroundStyle(theme.highlight)
            HStack(spacing: 10) {
                TextField("", text: $text, prompt: Text(own == nil || opponent == nil
                    ? tr("Give it a name", "Gi det et navn") : suggestedTitle)
                    .foregroundStyle(Color.white.opacity(0.55)))
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(.white)
                    .tint(theme.highlight)
                    .submitLabel(.done)
                    .frame(minHeight: 36)
                    .accessibilityLabel(tr("Name of the match", "Navn på oppgjøret"))
                    .accessibilityIdentifier("athlth-club-challenge-name")
                Image(systemName: "pencil")
                    .foregroundStyle(theme.highlight)
                    .accessibilityHidden(true)
            }
            Rectangle().fill(theme.highlight.opacity(0.45)).frame(height: 1)
        }
        .onChange(of: text) { _, value in onTitle(value) }
    }

    @ViewBuilder
    private var ownSide: some View {
        if ownChoices.count > 1 {
            Menu {
                ForEach(ownChoices) { club in
                    Button {
                        onOwn(club.id)
                    } label: {
                        if club.id == own?.id { Label(club.name, systemImage: "checkmark") } else { Text(club.name) }
                    }
                }
            } label: {
                side(own, placeholder: tr("Your club", "Din klubb"), action: tr("Change", "Bytt"))
            }
            .buttonStyle(.plain)
        } else {
            side(own, placeholder: tr("Your club", "Din klubb"), action: nil)
        }
    }

    private func side(_ club: Club?, placeholder: String, action: String?) -> some View {
        VStack(spacing: 7) {
            if let club {
                ATHLTHClubCrest(imageURL: club.imageURL, themeKey: club.themeKey, size: 74)
            } else {
                Image(systemName: "plus")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(theme.highlight)
                    .frame(width: 74, height: 74)
                    .background(.white.opacity(0.06), in: .rect(cornerRadius: 19))
                    .overlay {
                        RoundedRectangle(cornerRadius: 19)
                            .strokeBorder(theme.highlight.opacity(0.7), style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                    }
            }
            Text(club?.name ?? placeholder)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let action {
                Text(action)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.highlight)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Exercises

extension ATHLTHClubMeasurement {
    var symbol: String {
        switch metric {
        case "distance": return "point.topleft.down.to.point.bottomright.curvepath"
        case "repetitions": return "repeat"
        case "weight": return "scalemass"
        default: return "stopwatch"
        }
    }

    /// What wins: the fastest, the farthest, the most or the heaviest.
    var kindTitle: String {
        var title: String
        switch metric {
        case "distance": title = tr("Farthest", "Lengst")
        case "repetitions": title = tr("Most", "Flest")
        case "weight": title = tr("Heaviest", "Tyngst")
        default: title = tr("Fastest", "Raskest")
        }
        if let formatKind, let format = WorkoutBlockGroupKind(rawValue: formatKind) {
            title = format.title + " · " + title
        }
        if !routeName.isEmpty { title = routeName + " · " + title }
        return title
    }
}

/// Everything the clubs compete in, one line each.
struct ATHLTHClubExercisesCard: View, Equatable {
    struct Line: Equatable, Identifiable, Sendable {
        /// Nil for the first exercise.
        let round: UUID?
        let symbol: String
        let name: String
        let detail: String
        var id: String { round?.uuidString ?? "first" }
    }

    let lines: [Line]
    let canAdd: Bool
    let onAdd: () -> Void
    let onEdit: (UUID?) -> Void
    let onRemove: (UUID?) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.lines == rhs.lines && lhs.canAdd == rhs.canAdd
    }

    var body: some View {
        ATHLTHClubSectionCard(title: tr("What do you compete in?", "Hva skal dere konkurrere i?")) {
            if lines.isEmpty {
                Text(tr("Add the exercises one by one, the same way as in a competition. Both clubs compete in every exercise.",
                        "Legg til øvelsene én etter én, på samme måte som i en konkurranse. Begge klubbene konkurrerer i alle."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(lines) { line in
                        if line.id != lines.first?.id { Divider().padding(.leading, 56) }
                        row(line)
                    }
                }
            }
            if canAdd {
                Button(action: onAdd) {
                    ATHLTHClubCapsuleLabel(
                        title: lines.isEmpty ? tr("Add exercise", "Legg til øvelse")
                            : tr("Add another exercise", "Legg til en øvelse til"),
                        symbol: "plus", style: lines.isEmpty ? .filled : .soft)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-club-challenge-add-exercise")
            }
        }
    }

    private func row(_ line: Line) -> some View {
        HStack(spacing: 12) {
            Button { onEdit(line.round) } label: {
                HStack(spacing: 12) {
                    Image(systemName: line.symbol)
                        .font(.headline)
                        .foregroundStyle(CommunityClubTheme.midnight.highlight)
                        .frame(width: 44, height: 44)
                        .background(CommunityClubTheme.midnight.forest, in: .rect(cornerRadius: 13))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(line.detail)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Change the exercise", "Endre øvelsen"))
            Button { onRemove(line.round) } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Remove \(line.name)", "Fjern \(line.name)"))
        }
        .padding(.vertical, 8)
    }
}

/// One exercise while it is being chosen.
struct ATHLTHClubExerciseEdit {
    var measurement = ATHLTHClubMeasurement()
    var teamSize = 3
    var startsAt: Date
    var endsAt: Date
}

/// Choose one exercise. The next ones also have their own team and time.
struct ATHLTHClubExerciseSheet: View {
    let isNew: Bool
    let hasOwnTeamAndTime: Bool
    let earliest: Date
    let sizes: ClosedRange<Int>
    let sizeText: (Int) -> String
    let onSave: (ATHLTHClubExerciseEdit) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var edit: ATHLTHClubExerciseEdit

    init(edit: ATHLTHClubExerciseEdit, isNew: Bool, hasOwnTeamAndTime: Bool, earliest: Date,
         sizes: ClosedRange<Int>, sizeText: @escaping (Int) -> String,
         onSave: @escaping (ATHLTHClubExerciseEdit) -> Void) {
        self.isNew = isNew
        self.hasOwnTeamAndTime = hasOwnTeamAndTime
        self.earliest = earliest
        self.sizes = sizes
        self.sizeText = sizeText
        self.onSave = onSave
        _edit = State(initialValue: edit)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ATHLTHClubCompetitionExerciseMenu(selected: edit.measurement) { edit.measurement = $0 }
                    if hasOwnTeamAndTime, edit.measurement.isComplete {
                        ATHLTHClubSectionCard(title: tr("Team and time", "Lag og tid")) {
                            Stepper(value: $edit.teamSize, in: sizes) {
                                Text(sizeText(edit.teamSize))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                            }
                            ATHLTHClubPeriodPicker(
                                startsAt: edit.startsAt, endsAt: edit.endsAt, earliest: earliest,
                                onStart: { date in
                                    let length = edit.endsAt.timeIntervalSince(edit.startsAt)
                                    edit.startsAt = date
                                    edit.endsAt = date.addingTimeInterval(length)
                                },
                                onEnd: { edit.endsAt = $0 })
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .tint(ATHLTHPlanDesign.accentInk)
            .navigationTitle(isNew ? tr("Add exercise", "Legg til øvelse") : tr("Change exercise", "Endre øvelse"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    onSave(edit)
                    dismiss()
                } label: {
                    ATHLTHClubCapsuleLabel(title: isNew ? tr("Add exercise", "Legg til øvelse") : tr("Save", "Lagre"),
                                           symbol: isNew ? "plus" : "checkmark")
                }
                .buttonStyle(.plain)
                .disabled(!edit.measurement.isComplete)
                .opacity(edit.measurement.isComplete ? 1 : 0.45)
                .accessibilityIdentifier("athlth-club-challenge-save-exercise")
                .athlthClubBottomBar()
            }
        }
        .presentationDragIndicator(.visible)
    }
}

// MARK: - When

/// Start and end side by side. Tap one to change it in the calendar below.
struct ATHLTHClubPeriodPicker: View, Equatable {
    let startsAt: Date
    let endsAt: Date
    let earliest: Date
    let onStart: (Date) -> Void
    let onEnd: (Date) -> Void

    private enum Edge { case start, end }
    @State private var open: Edge?

    init(startsAt: Date, endsAt: Date, earliest: Date,
         onStart: @escaping (Date) -> Void, onEnd: @escaping (Date) -> Void) {
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.earliest = earliest
        self.onStart = onStart
        self.onEnd = onEnd
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.startsAt == rhs.startsAt && lhs.endsAt == rhs.endsAt
            // The earliest time follows the clock, so only whole hours count.
            && abs(lhs.earliest.timeIntervalSince(rhs.earliest)) < 3_600
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                tile(.start, title: tr("START", "START"), date: startsAt)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
                tile(.end, title: tr("END", "SLUTT"), date: endsAt)
            }
            if open == .start {
                calendar(startsAt, from: min(earliest, startsAt), onChange: onStart)
            } else if open == .end {
                calendar(endsAt, from: startsAt.addingTimeInterval(3_600), onChange: onEnd)
            }
        }
    }

    private func tile(_ edge: Edge, title: String, date: Date) -> some View {
        let isOpen = open == edge
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { open = isOpen ? nil : edge }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(isOpen ? CommunityClubTheme.midnight.highlight : ATHLTHPlanDesign.secondaryInk)
                Text(ATHLTHClubDateText.day(date))
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(isOpen ? Color.white : ATHLTHPlanDesign.ink)
                Text(tr("at ", "kl. ") + ATHLTHClubDateText.time(date))
                    .font(.subheadline)
                    .foregroundStyle(isOpen ? Color.white.opacity(0.75) : ATHLTHPlanDesign.secondaryInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
            .background(isOpen ? CommunityClubTheme.midnight.forest : ATHLTHPlanDesign.ink.opacity(0.05),
                        in: .rect(cornerRadius: 18))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? tr("Open", "Åpen") : tr("Closed", "Lukket"))
    }

    private func calendar(_ date: Date, from first: Date, onChange: @escaping (Date) -> Void) -> some View {
        let selection = Binding(get: { date }, set: { onChange($0) })
        return VStack(spacing: 6) {
            DatePicker("", selection: selection, in: first..., displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
            Divider()
            DatePicker(tr("Time", "Klokkeslett"), selection: selection, in: first..., displayedComponents: [.hourAndMinute])
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
        }
        .tint(ATHLTHPlanDesign.accentInk)
        .environment(\.locale, ATHLTHClubDateText.locale)
        .transition(.opacity)
    }
}

/// When the match runs, how long it lasts, and what happens before it.
struct ATHLTHClubTimeCard: View, Equatable {
    let startsAt: Date
    let endsAt: Date
    let earliest: Date
    let registration: String
    let lineup: String
    let onStart: (Date) -> Void
    let onEnd: (Date) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.startsAt == rhs.startsAt && lhs.endsAt == rhs.endsAt
            && lhs.registration == rhs.registration && lhs.lineup == rhs.lineup
            && abs(lhs.earliest.timeIntervalSince(rhs.earliest)) < 3_600
    }

    var body: some View {
        ATHLTHClubSectionCard(title: tr("When?", "Når?")) {
            ATHLTHClubPeriodPicker(startsAt: startsAt, endsAt: endsAt, earliest: earliest,
                                   onStart: onStart, onEnd: onEnd)
            Text(tr("Lasts ", "Varer ") + ATHLTHClubDateText.length(from: startsAt, to: endsAt))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(maxWidth: .infinity)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                step("person.badge.plus", tr("Sign-up open until ", "Påmelding til ") + registration)
                step("person.3", tr("Teams ready ", "Lagene er klare ") + lineup)
            }
        }
    }

    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.footnote)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }
}
