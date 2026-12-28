import CoreImage.CIFilterBuiltins
import EventKit
import EventKitUI
import SwiftUI

// MARK: - Workout page

/// Shown when a workout is full: wait for a spot without being signed up.
struct TrainTogetherWaitlistCard: View {
    let waiting: Bool
    let count: Int
    let working: Bool
    let onToggle: () -> Void

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 10) {
            Text(ATHLTHLocalization.choose(english: "The workout is full", norwegian: "Økten er full"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(waiting
                 ? ATHLTHLocalization.choose(
                    english: "You're on the waitlist. You'll be told if a spot opens, and the first to join gets it.",
                    norwegian: "Du står på venteliste. Du får beskjed om det blir ledig, og førstemann får plassen.")
                 : ATHLTHLocalization.choose(
                    english: "Join the waitlist to be told if a spot opens.",
                    norwegian: "Sett deg på venteliste for å få beskjed om det blir ledig."))
                .font(.subheadline)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if count > 0 {
                Text(ATHLTHLocalization.format(english: "%d waiting", norwegian: "%d på venteliste", count))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
            TrainTogetherWideButton(
                title: waiting
                    ? ATHLTHLocalization.choose(english: "Leave the waitlist", norwegian: "Fjern meg fra ventelisten")
                    : ATHLTHLocalization.choose(english: "Join the waitlist", norwegian: "Sett meg på venteliste"),
                prominent: !waiting,
                action: onToggle
            )
            .disabled(working)
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
    }
}

/// QR code for people standing next to you, and the system calendar editor.
struct TrainTogetherShareRow: View {
    let post: TrainTogetherPost
    let canAddToCalendar: Bool

    @State private var showingQR = false
    @State private var showingCalendar = false

    var body: some View {
        HStack(spacing: 10) {
            TrainTogetherWideButton(
                title: ATHLTHLocalization.choose(english: "QR code", norwegian: "QR-kode"),
                prominent: false
            ) {
                showingQR = true
            }
            if canAddToCalendar {
                TrainTogetherWideButton(
                    title: ATHLTHLocalization.choose(english: "Add to calendar", norwegian: "Legg i kalender"),
                    prominent: false
                ) {
                    showingCalendar = true
                }
            }
        }
        .sheet(isPresented: $showingQR) {
            TrainTogetherQRSheet(post: post)
        }
        .sheet(isPresented: $showingCalendar) {
            TrainTogetherCalendarEditor(post: post) { showingCalendar = false }
                .ignoresSafeArea()
        }
    }
}

struct TrainTogetherQRSheet: View {
    @Environment(\.dismiss) private var dismiss

    let post: TrainTogetherPost

    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(post.title)
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .multilineTextAlignment(.center)
                if let image {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260)
                        .padding(16)
                        .background(Color.white, in: .rect(cornerRadius: 20))
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "QR code for this workout", norwegian: "QR-kode til denne økten"))
                }
                Text(ATHLTHLocalization.choose(
                    english: "Scan with the iPhone camera. Opens ATHLTH for those who are allowed to see the workout.",
                    norwegian: "Skann med iPhone-kameraet. Åpner ATHLTH for dem som har lov til å se økten."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                }
            }
        }
        .task { image = Self.makeImage(ATHLTHTrainTogetherLink(id: post.id).appURL.absoluteString) }
    }

    private static func makeImage(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// Apple's own editor: the athlete reviews and saves, so ATHLTH never reads
/// the calendar and needs no calendar permission.
struct TrainTogetherCalendarEditor: UIViewControllerRepresentable {
    let post: TrainTogetherPost
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = post.title
        event.startDate = post.scheduledStart
        event.endDate = post.scheduledStart.addingTimeInterval(TimeInterval((post.durationMinutes ?? 60) * 60))
        event.location = post.broadArea
        event.url = ATHLTHTrainTogetherLink(id: post.id).appURL
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, @preconcurrency EKEventEditViewDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        @MainActor
        func eventEditViewController(_ controller: EKEventEditViewController,
                                     didCompleteWith action: EKEventEditViewAction) {
            onFinish()
        }
    }
}

/// The workout opened from a QR code or a link.
struct TrainTogetherLinkedWorkoutView: View {
    let postID: UUID

    @StateObject private var marketplace = TrainTogetherMarketplaceStore()

    var body: some View {
        TrainTogetherPostDetailView(postID: postID)
            .environmentObject(marketplace)
    }
}

// MARK: - Invite tab

struct TrainTogetherPartnersStrip: View {
    let partners: [TrainTogetherPartner]
    let onCreate: (TrainTogetherInvitee) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ATHLTHLocalization.choose(english: "YOUR TRAINING PARTNERS", norwegian: "DINE TRENINGSVENNER"))
                .font(.caption.weight(.bold))
                .kerning(0.8)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(partners) { partner in
                        Button {
                            onCreate(TrainTogetherInvitee(id: partner.userID, name: partner.displayName))
                        } label: {
                            card(partner)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(ATHLTHLocalization.choose(
                            english: "Sets up a workout with this person",
                            norwegian: "Setter opp en økt med denne personen"))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func card(_ partner: TrainTogetherPartner) -> some View {
        VStack(spacing: 6) {
            SocialAvatar(profile: partner.card, size: 48)
            Text(partner.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text(ATHLTHLocalization.format(english: "%d together", norwegian: "%d sammen", partner.workouts))
                .font(.caption2)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            if partner.weekStreak > 1 {
                Label(ATHLTHLocalization.format(english: "%d weeks", norwegian: "%d uker", partner.weekStreak),
                      systemImage: "flame.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .frame(width: 108)
        .padding(.vertical, 12)
        .athlthTrainTogetherCard(radius: 18, subtle: true)
    }
}

struct TrainTogetherHabitsSection: View {
    let habits: [TrainTogetherHabit]
    let mine: TrainTogetherMyHabit?
    let onEdit: () -> Void
    let onCreate: (TrainTogetherInvitee) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(english: "USUALLY TRAINS", norwegian: "PLEIER Å TRENE"))
                    .font(.caption.weight(.bold))
                    .kerning(0.8)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(mine == nil
                       ? ATHLTHLocalization.choose(english: "Add mine", norwegian: "Legg til mine")
                       : ATHLTHLocalization.choose(english: "Edit mine", norwegian: "Endre mine"),
                       action: onEdit)
                    .font(.subheadline.weight(.semibold))
                    .tint(ATHLTHTrainTogetherDesign.accent)
                    .frame(minHeight: 44)
            }
            if habits.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Friends and club members who share their usual times show up here.",
                    norwegian: "Venner og klubbmedlemmer som deler når de pleier å trene, vises her."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
            ForEach(habits) { habit in
                row(habit)
            }
        }
    }

    private func row(_ habit: TrainTogetherHabit) -> some View {
        HStack(spacing: 12) {
            SocialAvatar(profile: habit.card, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(habit.displayName)
                    .font(.subheadline.weight(.semibold))
                Text(summary(habit))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            TrainTogetherPillButton(
                title: ATHLTHLocalization.choose(english: "Invite", norwegian: "Inviter"),
                prominent: false
            ) {
                onCreate(TrainTogetherInvitee(id: habit.userID, name: habit.displayName))
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(12)
        .athlthTrainTogetherCard(radius: 18, subtle: true)
    }

    private func summary(_ habit: TrainTogetherHabit) -> String {
        [
            habit.sports.map { TrainTogetherSport.title(rawValue: $0) }.joined(separator: ", "),
            habit.days.sorted().map(TrainTogetherWeekday.title).joined(separator: " "),
            habit.dayparts.compactMap { TrainTogetherDaypart(rawValue: $0)?.title }.joined(separator: ", "),
            habit.area
        ].joined(separator: " · ")
    }
}

struct TrainTogetherHabitSheet: View {
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var sports: Set<String> = [WorkoutKind.running.rawValue]
    @State private var days: Set<Int> = []
    @State private var dayparts: Set<String> = [TrainTogetherDaypart.evening.rawValue]
    @State private var area = ""
    @State private var includeClub = false

    private let sportKinds: [WorkoutKind] = [.running, .strength, .walking, .custom]

    var body: some View {
        NavigationStack {
            Form {
                Section(ATHLTHLocalization.choose(english: "What", norwegian: "Hva")) {
                    ForEach(sportKinds, id: \.rawValue) { kind in
                        toggle(TrainTogetherSport.title(kind), value: kind.rawValue, in: $sports)
                    }
                }
                Section(ATHLTHLocalization.choose(english: "Which days", norwegian: "Hvilke dager")) {
                    ForEach(1...7, id: \.self) { day in
                        toggle(TrainTogetherWeekday.title(day), value: day, in: $days)
                    }
                }
                Section(ATHLTHLocalization.choose(english: "Time of day", norwegian: "Tid på døgnet")) {
                    ForEach(TrainTogetherDaypart.allCases) { part in
                        toggle(part.title, value: part.rawValue, in: $dayparts)
                    }
                }
                Section {
                    TextField(ATHLTHLocalization.choose(english: "Area, for example Sentrum",
                                                        norwegian: "Område, for eksempel Sentrum"),
                              text: $area)
                    Toggle(ATHLTHLocalization.choose(english: "Also show to my clubs",
                                                     norwegian: "Vis også til klubbene mine"),
                           isOn: $includeClub)
                } header: {
                    Text(ATHLTHLocalization.choose(english: "Where", norwegian: "Hvor"))
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "Friends see this. It is never shown to people you don't know.",
                        norwegian: "Venner ser dette. Det vises aldri til folk du ikke kjenner."))
                }
                if hub.myHabit != nil {
                    Button(ATHLTHLocalization.choose(english: "Stop sharing", norwegian: "Slutt å dele"),
                           role: .destructive, action: remove)
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Usual training", norwegian: "Pleier å trene"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre"), action: save)
                        .disabled(!isComplete || hub.isWorking)
                }
            }
            .onAppear(perform: prefill)
        }
    }

    private var trimmedArea: String { area.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isComplete: Bool {
        !sports.isEmpty && !days.isEmpty && !dayparts.isEmpty && (2...80).contains(trimmedArea.count)
    }

    private func toggle<Value: Hashable>(_ title: String, value: Value, in selection: Binding<Set<Value>>) -> some View {
        Toggle(title, isOn: Binding(
            get: { selection.wrappedValue.contains(value) },
            set: { isOn in
                if isOn {
                    selection.wrappedValue.insert(value)
                } else {
                    selection.wrappedValue.remove(value)
                }
            }
        ))
    }

    private func prefill() {
        guard let current = hub.myHabit else { return }
        sports = Set(current.sports)
        days = Set(current.days)
        dayparts = Set(current.dayparts)
        area = current.area
        includeClub = current.audience == "club"
    }

    private func save() {
        let habit = TrainTogetherMyHabit(
            userID: session.profile.userID,
            sports: sports.sorted(),
            days: days.sorted(),
            dayparts: dayparts.sorted(),
            area: trimmedArea,
            audience: includeClub ? "club" : "friends"
        )
        Task {
            if await hub.saveHabit(habit) { dismiss() }
        }
    }

    private func remove() {
        Task {
            if await hub.clearHabit() { dismiss() }
        }
    }
}
