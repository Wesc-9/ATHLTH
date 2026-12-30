import SwiftUI

/// The editorial cards of the Train Together setup: a midnight header card for
/// name and time, and calm white sections with selectable tiles below it.
enum ATHLTHSetupStyle {
    static let midnight = Color(red: 0.063, green: 0.102, blue: 0.188)
    static let midnightSoft = Color(red: 0.149, green: 0.212, blue: 0.361)
    static let champagne = Color(red: 0.85, green: 0.76, blue: 0.58)

    static var midnightFill: LinearGradient {
        LinearGradient(colors: [midnight, midnightSoft],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The shadow belongs to the plain shape. On the whole card it had to be
    /// worked out again from every text and icon while scrolling.
    @MainActor static func cardBackground(radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(ATHLTHPlanDesign.surface)
            .shadow(color: .black.opacity(0.07), radius: 12, y: 6)
    }
}

struct ATHLTHSetupSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(1.6)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ATHLTHSetupStyle.cardBackground(radius: 24) }
    }
}

/// One of two or three side-by-side choices. The chosen one turns midnight.
struct ATHLTHSetupTile: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon)
                        .font(.body.weight(.medium))
                        .foregroundStyle(selected ? ATHLTHSetupStyle.champagne : ATHLTHPlanDesign.accentInk)
                    Spacer(minLength: 4)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.footnote)
                        .foregroundStyle(selected ? ATHLTHSetupStyle.champagne : ATHLTHPlanDesign.secondaryInk.opacity(0.5))
                }
                .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(selected ? Color.white.opacity(0.72) : ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                if selected {
                    shape.fill(ATHLTHSetupStyle.midnightFill)
                } else {
                    shape.strokeBorder(ATHLTHPlanDesign.accent.opacity(0.24), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Name, day and start time. The next four days are one tap; any other day
/// comes from the calendar behind the last chip.
struct ATHLTHSessionDetailsCard: View {
    @Binding var name: String
    @Binding var scheduledTime: Date
    var type: ATHLTHPlannedWorkoutType? = nil
    var footnote = ATHLTHLocalization.choose(
        english: "Your friend approves the workout and can suggest another time.",
        norwegian: "Vennen godkjenner økten, og kan foreslå et annet tidspunkt.")
    @State private var showsCalendar = false

    private var locale: Locale {
        Locale(identifier: ATHLTHLocalization.isNorwegian ? "nb_NO" : "en_GB")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            // The allowed range only moves at minute boundaries.
            TimelineView(.everyMinute) { context in
                schedule(now: context.date)
            }
        }
        .background { ATHLTHSetupStyle.cardBackground(radius: 26) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "SESSION DETAILS", norwegian: "ØKTDETALJER"))
                    .font(.caption.weight(.semibold))
                    .tracking(1.6)
                    .foregroundStyle(ATHLTHSetupStyle.champagne)
                Spacer(minLength: 4)
                if let type { TrainTogetherTypeTag(type: type, onDark: true) }
            }
            HStack(spacing: 10) {
                TextField("", text: $name, prompt: Text(ATHLTHLocalization.choose(
                    english: "Name the workout", norwegian: "Navn på treningsøkten"))
                    .foregroundStyle(Color.white.opacity(0.55)))
                    .font(.system(.title2, design: .serif).weight(.medium))
                    .foregroundStyle(.white)
                    .tint(ATHLTHSetupStyle.champagne)
                    .submitLabel(.done)
                    .frame(minHeight: 40)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Workout name", norwegian: "Navn på treningsøkten"))
                Image(systemName: "pencil")
                    .foregroundStyle(ATHLTHSetupStyle.champagne)
                    .accessibilityHidden(true)
            }
            Rectangle()
                .fill(ATHLTHSetupStyle.champagne.opacity(0.45))
                .frame(height: 1)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHSetupStyle.midnightFill,
                    in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous))
    }

    private func schedule(now: Date) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let days = (0..<4).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let isOtherDay = !days.contains { calendar.isDate($0, inSameDayAs: scheduledTime) }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(days, id: \.self) { day in
                    dayChip(day, calendar: calendar, now: now)
                }
                calendarChip(isOtherDay: isOtherDay)
            }
            if showsCalendar {
                DatePicker(ATHLTHLocalization.choose(english: "Date", norwegian: "Dato"),
                           selection: $scheduledTime, in: now..., displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(ATHLTHPlanDesign.accentInk)
            }
            DatePicker(ATHLTHLocalization.choose(english: "Start time", norwegian: "Starttidspunkt"),
                       selection: $scheduledTime, in: now..., displayedComponents: [.hourAndMinute])
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(ATHLTHPlanDesign.accent)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
    }

    private func dayChip(_ day: Date, calendar: Calendar, now: Date) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: scheduledTime)
        let top: String
        if calendar.isDate(day, inSameDayAs: now) {
            top = ATHLTHLocalization.choose(english: "Today", norwegian: "I dag")
        } else {
            top = day.formatted(.dateTime.weekday(.abbreviated).locale(locale))
        }
        return chip(top: top, bottom: day.formatted(.dateTime.day().locale(locale)),
                    selected: selected) {
            showsCalendar = false
            move(to: day, calendar: calendar, now: now)
        }
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)))
    }

    private func calendarChip(isOtherDay: Bool) -> some View {
        chip(top: isOtherDay
                ? scheduledTime.formatted(.dateTime.month(.abbreviated).locale(locale))
                : ATHLTHLocalization.choose(english: "Pick", norwegian: "Velg"),
             bottom: isOtherDay
                ? scheduledTime.formatted(.dateTime.day().locale(locale))
                : "⋯",
             selected: isOtherDay) {
            showsCalendar.toggle()
        }
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Pick another date", norwegian: "Velg en annen dato"))
    }

    private func chip(top: String, bottom: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(top)
                    .font(.caption2)
                    .foregroundStyle(selected ? ATHLTHSetupStyle.champagne : ATHLTHPlanDesign.secondaryInk)
                Text(bottom)
                    .font(.headline)
                    .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                if selected {
                    shape.fill(ATHLTHSetupStyle.midnightFill)
                } else {
                    shape.strokeBorder(ATHLTHPlanDesign.accent.opacity(0.24), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    /// Keeps the chosen clock time. A time that has already passed today moves
    /// to the next half hour, so the workout can still be sent.
    private func move(to day: Date, calendar: Calendar, now: Date) {
        let clock = calendar.dateComponents([.hour, .minute], from: scheduledTime)
        let moved = calendar.date(bySettingHour: clock.hour ?? 18,
                                  minute: clock.minute ?? 0,
                                  second: 0, of: day) ?? day
        guard moved <= now else {
            scheduledTime = moved
            return
        }
        let halfHour: TimeInterval = 1_800
        let next = (now.timeIntervalSinceReferenceDate / halfHour).rounded(.down) + 1
        scheduledTime = Date(timeIntervalSinceReferenceDate: next * halfHour)
    }
}
