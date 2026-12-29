import PhotosUI
import SwiftUI
import UIKit

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// The picture, name and goal of a weekly challenge, the same everywhere.
struct ATHLTHClubWeeklyCover: View {
    let item: ATHLTHClubWeeklyItem
    var photo: UIImage?
    let theme: CommunityClubTheme
    let caption: String
    /// Replaces the goal, for example with how far the club has come.
    var goal: String?
    var detail: String?
    var minHeight: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ATHLTHClubKicker(text: caption, color: .white.opacity(0.88))
            Text(item.title)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(3)
                    .frame(maxWidth: 250, alignment: .leading)
            }
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                Label(goal ?? ATHLTHClubWeeklyGoal.text(item.target, metric: item.metric), systemImage: item.metric.icon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.forest)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 28)
                    .background(.white, in: Capsule())
                if let detail {
                    Text(detail)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .background { picture }
        .clipShape(.rect(cornerRadius: 22))
        .contentShape(.rect(cornerRadius: 22))
    }

    private var picture: some View {
        ZStack {
            theme.gradient
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .athlthBoundedFill()
            } else if let artwork = item.artwork {
                ATHLTHClubWeeklyPicture(artwork: artwork).id(artwork)
            } else if let own = item.image, !own.isEmpty {
                ATHLTHArtworkImage(reference: own).athlthBoundedFill()
            }
            LinearGradient(colors: [.black.opacity(0.78), .black.opacity(0.50), .black.opacity(0.12)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .accessibilityHidden(true)
    }
}

extension ATHLTHClubWeeklyCover {
    /// A weekly challenge that exists, with how far the club has come.
    init(challenge: CommunityGroupChallengeRecord, progress: Double, theme: CommunityClubTheme) {
        let item = ATHLTHClubWeeklyItem(
            id: challenge.id.uuidString, title: challenge.title, summary: challenge.summary,
            metric: challenge.metric, target: challenge.targetValue, image: challenge.imageURL)
        let done = progress.formatted(.number.precision(.fractionLength(progress == progress.rounded() ? 0 : 1)))
        let target = ATHLTHClubWeeklyGoal.text(challenge.targetValue, metric: challenge.metric)
        self.init(item: item, theme: theme, caption: tr("Weekly challenge", "Ukens utfordring"),
                  goal: tr("\(done) of \(target)", "\(done) av \(target)"),
                  detail: challenge.clubTiming())
    }
}

/// Shows the small picture at once and the sharp one when it is ready, so the
/// list never waits for a large picture while scrolling.
private struct ATHLTHClubWeeklyPicture: View {
    @MainActor private static let sharp = NSCache<NSString, UIImage>()
    let artwork: ATHLTHStandardArtwork
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let shown = image ?? Self.sharp.object(forKey: artwork.rawValue as NSString)
                ?? artwork.resolvedThumbnailUIImage {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFill()
                    .athlthBoundedFill()
            }
        }
        .task {
            let key = artwork.rawValue as NSString
            guard image == nil, Self.sharp.object(forKey: key) == nil,
                  let full = artwork.resolvedUIImage, full.size.width > 0 else { return }
            let width: CGFloat = 1_200
            let size = CGSize(width: width, height: width * full.size.height / full.size.width)
            guard let ready = await full.byPreparingThumbnail(ofSize: size) else { return }
            Self.sharp.setObject(ready, forKey: key)
            image = ready
        }
    }
}

private struct ATHLTHClubWeeklyChip: View {
    let title: String
    var symbol: String?
    let selected: Bool
    let theme: CommunityClubTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title).lineLimit(1)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(selected ? theme.emerald : ATHLTHPlanDesign.surface, in: Capsule())
            .overlay { Capsule().stroke(ATHLTHPlanDesign.ink.opacity(selected ? 0 : 0.08), lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ATHLTHClubWeeklyBottomButton: View {
    let title: String
    let symbol: String
    let theme: CommunityClubTheme
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ATHLTHClubBottomLabel(title: title, symbol: symbol, theme: theme, busy: busy)
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

/// How many usually join. The goals follow this number.
private struct ATHLTHClubWeeklyPeople: View {
    @Binding var people: Int
    let limit: Int

    var body: some View {
        Stepper(value: $people, in: 1...max(limit, people, 1)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(people == 1 ? tr("1 person usually joins", "1 er vanligvis med")
                     : tr("\(people) people usually join", "\(people) er vanligvis med"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(tr("The goals are made to fit", "Målene tilpasses antallet"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .athlthPlanCard()
    }
}

/// The weekly plan in one row: what comes next, and when.
struct ATHLTHClubWeeklyPlanCard: View {
    let plan: ATHLTHClubWeeklyPlan?
    let taken: [ClosedRange<Date>]
    let theme: CommunityClubTheme
    var title = tr("Weekly challenge", "Ukens utfordring")
    /// Only those who can plan have somewhere to go.
    let onOpen: (() -> Void)?

    var body: some View {
        let next = plan?.next(taken: taken)
        if let onOpen {
            Button(action: onOpen) { row(next, opens: true) }.buttonStyle(.plain)
        } else if next != nil {
            row(next, opens: false)
        }
    }

    private func row(_ next: (item: ATHLTHClubWeeklyItem, start: Date)?, opens: Bool) -> some View {
        HStack(spacing: 13) {
            Image(systemName: next == nil ? "calendar.badge.plus" : "arrow.triangle.2.circlepath")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(theme.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(detail(next, opens: opens))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
        }
        .padding(14)
        .athlthPlanCard()
        .contentShape(.rect)
    }

    private func detail(_ next: (item: ATHLTHClubWeeklyItem, start: Date)?, opens: Bool) -> String {
        guard let next else {
            return tr("Choose one, or let a new one start by itself every week",
                      "Velg én, eller la en ny starte av seg selv hver uke")
        }
        let time = ATHLTHClubWeeklyCalendar.text(next.start, zone: plan?.zone ?? .current)
        return tr("Next: \(next.item.title) · \(time)", "Neste: \(next.item.title) · \(time)")
    }
}

/// The suggestions, with a filter for the kind of week.
private struct ATHLTHClubWeeklyIdeas: View {
    @Binding var people: Int
    let limit: Int
    let theme: CommunityClubTheme
    let onPick: (ATHLTHClubWeeklyItem) -> Void
    @State private var category: ATHLTHClubWeeklySuggestion.Category?

    private var ideas: [ATHLTHClubWeeklySuggestion] {
        ATHLTHClubWeeklySuggestion.available(month: Calendar.current.component(.month, from: Date()))
            .filter { category == nil || $0.category == category }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Ideas for the club", "Forslag til klubben"))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(tr("Made for doing something together. Everything can be changed.",
                        "Laget for å få til noe sammen. Alt kan endres."))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ATHLTHClubWeeklyPeople(people: $people, limit: limit)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ATHLTHClubWeeklyChip(title: tr("All", "Alle"), selected: category == nil, theme: theme) {
                        category = nil
                    }
                    ForEach(ATHLTHClubWeeklySuggestion.Category.allCases) { value in
                        ATHLTHClubWeeklyChip(title: value.title, symbol: value.symbol,
                                             selected: category == value, theme: theme) {
                            category = category == value ? nil : value
                        }
                    }
                }
            }
            LazyVStack(spacing: 12) {
                ForEach(ideas) { idea in
                    let item = idea.item(people: people)
                    Button { onPick(item) } label: {
                        ATHLTHClubWeeklyCover(
                            item: item, theme: theme, caption: idea.category.title,
                            detail: ATHLTHClubWeeklyGoal.share(item.target, people: people, metric: item.metric))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Choose, build or plan the club's weekly challenge.
struct ATHLTHClubWeeklyChallengeView: View {
    private enum Step: Hashable {
        case build(ATHLTHClubWeeklyItem)
        case plan
        case pick
        case planItem(ATHLTHClubWeeklyItem)
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    let group: CommunityGroupRecord
    @ObservedObject var weekly: ATHLTHClubWeeklyPlanModel

    @State private var path: [Step] = []
    @State private var people = 1
    @State private var draft = ATHLTHClubWeeklyPlanDraft()
    @State private var stored = ATHLTHClubWeeklyPlanDraft()
    @State private var ready = false
    @State private var askingToLeave = false

    private var theme: CommunityClubTheme { group.clubTheme }
    private var memberCount: Int { max(groups.members(in: group.id).count, 1) }
    private var taken: [ClosedRange<Date>] {
        ATHLTHClubWeeklyCalendar.taken(by: groups.challenges(in: group.id))
    }
    private var hasChanges: Bool { draft != stored }

    var body: some View {
        NavigationStack(path: $path) {
            page {
                ATHLTHClubWeeklyPlanCard(
                    plan: weekly.plan, taken: taken, theme: theme,
                    title: tr("Runs by itself", "Går av seg selv")
                ) { path.append(.plan) }
                if hasChanges {
                    Label(tr("The weekly plan has changes that are not saved", "Ukeplanen har endringer som ikke er lagret"),
                          systemImage: "exclamationmark.circle")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                ATHLTHClubWeeklyIdeas(people: $people, limit: memberCount, theme: theme) {
                    path.append(.build($0))
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar {
                    ATHLTHClubWeeklyBottomButton(title: tr("Build your own", "Bygg din egen"),
                                                 symbol: "slider.horizontal.3", theme: theme) {
                        path.append(.build(blank))
                    }
                }
            }
            .navigationTitle(tr("Weekly challenge", "Ukens utfordring"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) {
                        if hasChanges { askingToLeave = true } else { dismiss() }
                    }
                }
            }
            .navigationDestination(for: Step.self) { destination($0) }
        }
        .tint(theme.emerald)
        .interactiveDismissDisabled(hasChanges)
        .confirmationDialog(tr("The weekly plan is not saved", "Ukeplanen er ikke lagret"),
                            isPresented: $askingToLeave, titleVisibility: .visible) {
            Button(tr("Open the plan", "Åpne ukeplanen")) { path = [.plan] }
            Button(tr("Discard changes", "Forkast endringene"), role: .destructive) { dismiss() }
        }
        .task {
            guard !ready else { return }
            if !weekly.loaded { await weekly.load(groupID: group.id) }
            draft = ATHLTHClubWeeklyPlanDraft(plan: weekly.plan)
            stored = draft
            let active = groups.leaderboard(in: group.id).filter { $0.workoutCount > 0 }.count
            people = min(max(active, min(memberCount, 3)), memberCount)
            ready = true
        }
    }

    private var blank: ATHLTHClubWeeklyItem {
        ATHLTHClubWeeklyItem(
            metric: .workouts,
            target: ATHLTHClubWeeklyGoal.target(
                perMember: ATHLTHClubWeeklyGoal.perMember(.workouts, activity: nil), people: people, metric: .workouts),
            image: ATHLTHStandardArtwork.running.reference)
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content() }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ATHLTHPremiumCanvas(accent: theme.emerald.opacity(0.14)))
    }

    private func bottomBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 6) { content() }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .background(ATHLTHPlanDesign.canvas)
    }

    @ViewBuilder
    private func destination(_ step: Step) -> some View {
        switch step {
        case .build(let item):
            ATHLTHClubWeeklyBuilder(
                original: item, people: $people, limit: memberCount, theme: theme, taken: taken,
                weekday: draft.weekday, startMinute: draft.startMinute, purpose: .start,
                onStart: begin, onPlan: plan)
        case .planItem(let item):
            ATHLTHClubWeeklyBuilder(
                original: item, people: $people, limit: memberCount, theme: theme, taken: taken,
                weekday: draft.weekday, startMinute: draft.startMinute,
                purpose: draft.items.contains { $0.id == item.id } ? .change : .add,
                onStart: begin, onPlan: plan)
        case .pick:
            page {
                ATHLTHClubWeeklyIdeas(people: $people, limit: memberCount, theme: theme) {
                    path.append(.planItem($0))
                }
            }
            .navigationTitle(tr("Add to the plan", "Legg i ukeplanen"))
            .navigationBarTitleDisplayMode(.inline)
        case .plan:
            ATHLTHClubWeeklyPlanView(
                draft: $draft, hasChanges: hasChanges, theme: theme, taken: taken, people: people,
                onPick: { path.append(.pick) },
                onBuild: { path.append(.planItem(blank)) },
                onEdit: { path.append(.planItem($0)) },
                onSave: save)
        }
    }

    private func plan(_ item: ATHLTHClubWeeklyItem) {
        draft.put(item)
        path = [.plan]
    }

    /// Returns what went wrong, or nil when the challenge exists.
    private func begin(_ item: ATHLTHClubWeeklyItem, start: Date, days: Int, photo: Data?) async -> String? {
        let from = max(start, Date())
        let created = await groups.createChallenge(
            groupID: group.id, title: item.title, summary: item.summary, metric: item.metric,
            targetValue: item.target, startsAt: from,
            endsAt: ATHLTHClubWeeklyCalendar.end(of: from, days: days),
            imageData: photo, imageReference: item.image,
            activityConfiguration: item.configuration, featureAsWeekly: true)
        guard created else {
            return groups.errorMessage ?? tr("The challenge could not be created.", "Utfordringen kunne ikke opprettes.")
        }
        // Unsaved changes in the plan are shown instead of thrown away.
        if hasChanges { path = [.plan] } else { dismiss() }
        return nil
    }

    private func save() async -> Bool {
        guard await weekly.save(draft, groupID: group.id) else { return false }
        draft = ATHLTHClubWeeklyPlanDraft(plan: weekly.plan)
        stored = draft
        return true
    }
}

/// Everything about one weekly challenge on one page, with the result on top.
private struct ATHLTHClubWeeklyBuilder: View {
    enum Purpose { case start, add, change }
    private enum When: Hashable { case now, nextWeek, custom }

    let original: ATHLTHClubWeeklyItem
    @Binding var people: Int
    let limit: Int
    let theme: CommunityClubTheme
    let taken: [ClosedRange<Date>]
    let weekday: Int
    let startMinute: Int
    let purpose: Purpose
    let onStart: @MainActor (ATHLTHClubWeeklyItem, Date, Int, Data?) async -> String?
    let onPlan: (ATHLTHClubWeeklyItem) -> Void

    @State private var item = ATHLTHClubWeeklyItem()
    @State private var targetText = ""
    @State private var when: When = .now
    @State private var custom = Date()
    @State private var days = 7
    @State private var artwork: ATHLTHStandardArtwork?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photo: Data?
    @State private var photoPreview: UIImage?
    @State private var saving = false
    @State private var problem: String?
    @State private var ready = false
    @FocusState private var editingTarget: Bool

    private var perMember: Double {
        if let idea = ATHLTHClubWeeklySuggestion.all.first(where: { $0.id == item.suggestion }),
           idea.metric == item.metric, idea.activity == item.activity {
            return idea.perMember
        }
        return ATHLTHClubWeeklyGoal.perMember(item.metric, activity: item.activity)
    }

    private var nextWeek: Date {
        ATHLTHClubWeeklyCalendar.starts(weekday: weekday, minute: startMinute, days: days,
                                        after: Date(), count: 1, taken: taken).first ?? Date()
    }

    private var start: Date {
        switch when {
        case .now: Date()
        case .nextWeek: nextWeek
        case .custom: custom
        }
    }

    /// A challenge without a name gets its goal as the name.
    private var finished: ATHLTHClubWeeklyItem {
        var result = item
        let name = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        result.title = name.isEmpty ? automaticTitle : name
        result.summary = item.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        result.image = artwork?.reference
        return result
    }

    private var automaticTitle: String {
        let goal = ATHLTHClubWeeklyGoal.text(item.target, metric: item.metric)
        return tr("\(goal) in one week", "\(goal) på én uke")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ATHLTHClubWeeklyCover(
                    item: finished, photo: photoPreview, theme: theme,
                    caption: activityTitle(item.activity),
                    detail: ATHLTHClubWeeklyGoal.share(item.target, people: people, metric: item.metric),
                    minHeight: 190)
                countsCard
                goalCard
                if purpose == .start { timeCard }
                wordsCard
                pictureCard
            }
            .padding(16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ATHLTHPremiumCanvas(accent: theme.emerald.opacity(0.14)))
        .safeAreaInset(edge: .bottom) { buttons }
        .navigationTitle(purpose == .change ? tr("Change challenge", "Endre utfordring")
                         : tr("Your challenge", "Din utfordring"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("Done", "Ferdig")) {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .alert(tr("Could not create the challenge", "Kunne ikke opprette utfordringen"),
               isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) { problem = nil }
        } message: { Text(problem ?? "") }
        .onAppear {
            guard !ready else { return }
            item = original
            artwork = original.artwork
            targetText = Self.plain(original.target)
            custom = nextWeek
            when = ATHLTHClubWeeklyCalendar.isFree(Date(), days: days, taken: taken) ? .now : .nextWeek
            ready = true
        }
        .onChange(of: people) { old, new in
            // A goal typed by hand is left alone.
            guard ready, let chosen = level(people: old) else { return }
            set(chosen, people: new)
        }
        .onChange(of: photo) { _, data in photoPreview = data.flatMap { UIImage(data: $0) } }
        .onChange(of: editingTarget) { _, editing in
            if !editing { targetText = Self.plain(item.target) }
        }
    }

    // MARK: Parts

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func chips<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { content() }
        }
    }

    private var countsCard: some View {
        card(tr("What counts?", "Hva teller?")) {
            chips {
                ForEach(ATHLTHClubWeeklyItem.activities, id: \.self) { activity in
                    ATHLTHClubWeeklyChip(title: activityTitle(activity), symbol: activitySymbol(activity),
                                         selected: item.activity == activity, theme: theme) {
                        item.choose(activity: activity)
                        set(.fitting, people: people)
                    }
                }
            }
            chips {
                ForEach(ATHLTHClubWeeklyItem.metrics) { metric in
                    ATHLTHClubWeeklyChip(title: metricTitle(metric), symbol: metric.icon,
                                         selected: item.metric == metric, theme: theme) {
                        item.choose(metric: metric)
                        set(.fitting, people: people)
                    }
                }
            }
        }
    }

    private var goalCard: some View {
        card(tr("The club's goal", "Målet for klubben")) {
            HStack(spacing: 8) {
                ForEach(ATHLTHClubWeeklyGoal.Level.allCases) { value in
                    let selected = level(people: people) == value
                    Button { set(value, people: people) } label: {
                        VStack(spacing: 3) {
                            Text(value.title).font(.footnote.weight(.semibold))
                            Text(ATHLTHClubWeeklyGoal.text(target(value, people: people), metric: item.metric))
                                .font(.caption2)
                                .opacity(0.8)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(selected ? theme.emerald : theme.emerald.opacity(0.07), in: .rect(cornerRadius: 16))
                        .contentShape(.rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 12) {
                stepButton("minus", tr("Lower goal", "Lavere mål"), by: -1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    TextField("0", text: $targetText)
                        .keyboardType(.decimalPad)
                        .focused($editingTarget)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.title, design: .serif).weight(.semibold))
                        .fixedSize(horizontal: true, vertical: false)
                        .onChange(of: targetText) { _, text in
                            guard editingTarget else { return }
                            item.target = Self.number(text) ?? 0
                        }
                        .accessibilityLabel(tr("Goal", "Mål"))
                    Text(unit).font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(maxWidth: .infinity)
                stepButton("plus", tr("Higher goal", "Høyere mål"), by: 1)
            }
            Divider()
            Stepper(value: $people, in: 1...max(limit, people, 1)) {
                Text(people == 1 ? tr("With 1 person", "Når 1 er med") : tr("With \(people) people", "Når \(people) er med"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
            }
            Text(tr("Everyone adds to the same goal. Only workouts by members who join count, once each.",
                    "Alle bidrar til samme mål. Bare økter fra medlemmer som er med teller, og hver økt teller én gang."))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stepButton(_ symbol: String, _ label: String, by direction: Double) -> some View {
        Button {
            let step = ATHLTHClubWeeklyGoal.step(for: item.target, metric: item.metric)
            item.target = max(item.target + direction * step, step)
            editingTarget = false
            targetText = Self.plain(item.target)
        } label: {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(theme.emerald)
                .frame(width: 46, height: 46)
                .background(theme.emerald.opacity(0.09), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var timeCard: some View {
        card(tr("When?", "Når?")) {
            chips {
                ATHLTHClubWeeklyChip(title: tr("Now", "Nå"), symbol: "bolt.fill", selected: when == .now, theme: theme) {
                    when = .now
                }
                ATHLTHClubWeeklyChip(title: ATHLTHClubWeeklyCalendar.text(nextWeek), symbol: "calendar",
                                     selected: when == .nextWeek, theme: theme) { when = .nextWeek }
                ATHLTHClubWeeklyChip(title: tr("Choose time", "Velg tid"), symbol: "clock",
                                     selected: when == .custom, theme: theme) { when = .custom }
            }
            if when == .custom {
                DatePicker(tr("Starts", "Starter"), selection: $custom, in: Date()...,
                           displayedComponents: [.date, .hourAndMinute])
                    .font(.subheadline)
            }
            chips {
                ForEach([3, 5, 7], id: \.self) { value in
                    ATHLTHClubWeeklyChip(title: tr("\(value) days", "\(value) dager"),
                                         selected: days == value, theme: theme) { days = value }
                }
            }
            Label(tr("Ends \(ATHLTHClubWeeklyCalendar.text(ATHLTHClubWeeklyCalendar.end(of: start, days: days)))",
                     "Slutter \(ATHLTHClubWeeklyCalendar.text(ATHLTHClubWeeklyCalendar.end(of: start, days: days)))"),
                  systemImage: "flag.checkered")
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            if !ATHLTHClubWeeklyCalendar.isFree(start, days: days, taken: taken) {
                Label(tr("The club already has a weekly challenge then. They will run at the same time.",
                         "Klubben har allerede en ukesutfordring da. De vil gå samtidig."),
                      systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var wordsCard: some View {
        card(tr("Name and text", "Navn og tekst")) {
            TextField(automaticTitle, text: $item.title)
                .font(.headline)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(theme.emerald.opacity(0.06), in: .rect(cornerRadius: 14))
                .accessibilityLabel(tr("Name", "Navn"))
            TextField(tr("A few words that make people want to join", "Noen ord som gir lyst til å bli med"),
                      text: $item.summary, axis: .vertical)
                .lineLimit(2...5)
                .font(.subheadline)
                .padding(14)
                .background(theme.emerald.opacity(0.06), in: .rect(cornerRadius: 14))
                .accessibilityLabel(tr("Text", "Tekst"))
        }
    }

    private var pictureCard: some View {
        card(tr("Picture", "Bilde")) {
            if purpose == .start {
                CommunityContentCoverPicker(selectedPhoto: $selectedPhoto, imageData: $photo,
                                            selectedArtwork: $artwork, placeholderIcon: "trophy.fill",
                                            showsPreview: false)
            } else {
                // Challenges that start by themselves use ATHLTH's own pictures.
                ATHLTHStandardArtworkPicker(selection: $artwork)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            switch purpose {
            case .start:
                ATHLTHClubWeeklyBottomButton(
                    title: when == .now ? tr("Start now", "Start nå")
                        : tr("Start \(ATHLTHClubWeeklyCalendar.text(start))", "Start \(ATHLTHClubWeeklyCalendar.text(start))"),
                    symbol: when == .now ? "bolt.fill" : "calendar.badge.clock", theme: theme, busy: saving
                ) { begin() }
                Button(tr("Add to the weekly plan instead", "Legg i ukeplanen i stedet")) { onPlan(finished) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .disabled(saving)
            case .add:
                ATHLTHClubWeeklyBottomButton(title: tr("Add to the weekly plan", "Legg i ukeplanen"),
                                             symbol: "plus", theme: theme) { onPlan(finished) }
            case .change:
                ATHLTHClubWeeklyBottomButton(title: tr("Use the change", "Bruk endringen"),
                                             symbol: "checkmark", theme: theme) { onPlan(finished) }
            }
        }
        .disabled(!finished.isReady)
        .opacity(finished.isReady ? 1 : 0.5)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.canvas)
    }

    // MARK: Values

    private func target(_ level: ATHLTHClubWeeklyGoal.Level, people: Int) -> Double {
        ATHLTHClubWeeklyGoal.target(perMember: perMember, people: people, level: level, metric: item.metric)
    }

    /// The level the goal is on now, or nil when it was typed by hand.
    private func level(people: Int) -> ATHLTHClubWeeklyGoal.Level? {
        let order: [ATHLTHClubWeeklyGoal.Level] = [.fitting, .light, .tough]
        return order.first { target($0, people: people) == item.target }
    }

    private func set(_ level: ATHLTHClubWeeklyGoal.Level, people: Int) {
        editingTarget = false
        item.target = target(level, people: people)
        targetText = Self.plain(item.target)
    }

    private func begin() {
        guard !saving else { return }
        saving = true
        let chosen = finished, from = start, length = days, picture = photo
        Task {
            problem = await onStart(chosen, from, length, picture)
            saving = false
        }
    }

    private var unit: String {
        switch item.metric {
        case .distanceKM: "km"
        case .activeMinutes: "min"
        case .strengthVolume: "kg"
        case .strengthReps: tr("reps", "repetisjoner")
        default: tr("workouts", "økter")
        }
    }

    private func metricTitle(_ metric: CommunityGroupChallengeMetric) -> String {
        switch metric {
        case .distanceKM: tr("Kilometres", "Kilometer")
        case .activeMinutes: tr("Active minutes", "Aktive minutter")
        case .strengthVolume: tr("Kilos lifted", "Løftede kilo")
        case .strengthReps: tr("Repetitions", "Repetisjoner")
        default: tr("Workouts", "Økter")
        }
    }

    private func activityTitle(_ activity: String?) -> String {
        switch activity {
        case "running": tr("Running", "Løping")
        case "walking": tr("Walking", "Gåtur")
        case "cycling": tr("Cycling", "Sykling")
        case "strength": tr("Strength", "Styrke")
        default: tr("All workouts", "All trening")
        }
    }

    private func activitySymbol(_ activity: String?) -> String {
        switch activity {
        case "running": "figure.run"
        case "walking": "figure.walk"
        case "cycling": "bicycle"
        case "strength": "dumbbell.fill"
        default: "circle.grid.2x2.fill"
        }
    }

    private static func plain(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(value == value.rounded() ? 0 : 1)))
    }

    private static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace })
    }
}

/// The list that runs by itself, week after week.
private struct ATHLTHClubWeeklyPlanView: View {
    @Binding var draft: ATHLTHClubWeeklyPlanDraft
    let hasChanges: Bool
    let theme: CommunityClubTheme
    let taken: [ClosedRange<Date>]
    let people: Int
    let onPick: () -> Void
    let onBuild: () -> Void
    let onEdit: (ATHLTHClubWeeklyItem) -> Void
    let onSave: @MainActor () async -> Bool

    @State private var saving = false
    @State private var failed = false
    @State private var savedNow = false

    private static let filled = 8

    private func starts(_ count: Int) -> [Date] {
        ATHLTHClubWeeklyCalendar.starts(
            weekday: draft.weekday, minute: draft.startMinute, days: draft.durationDays,
            after: Date(), count: count, zone: draft.zone, taken: taken)
    }

    private var time: Binding<Date> {
        let calendar = Calendar.current
        return Binding(
            get: {
                calendar.date(bySettingHour: draft.startMinute / 60, minute: draft.startMinute % 60,
                              second: 0, of: Date()) ?? Date()
            },
            set: {
                let parts = calendar.dateComponents([.hour, .minute], from: $0)
                draft.startMinute = (parts.hour ?? 6) * 60 + (parts.minute ?? 0)
            }
        )
    }

    /// Monday first, in the language of the phone.
    private var weekdays: [String] {
        let names = Calendar.current.standaloneWeekdaySymbols
        return (1...7).map { names[$0 % 7] }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                timeCard
                queueCard
                if failed {
                    Label(tr("The plan was not saved. Check your connection and try again.",
                             "Ukeplanen ble ikke lagret. Sjekk nettet og prøv igjen."), systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPremiumCanvas(accent: theme.emerald.opacity(0.14)))
        .safeAreaInset(edge: .bottom) {
            ATHLTHClubWeeklyBottomButton(
                title: savedNow && !hasChanges ? tr("Saved", "Lagret") : tr("Save weekly plan", "Lagre ukeplanen"),
                symbol: "checkmark", theme: theme, busy: saving
            ) { save() }
            .disabled(!hasChanges || !draft.canSave)
            .opacity(hasChanges && draft.canSave ? 1 : 0.5)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .background(ATHLTHPlanDesign.canvas)
        }
        .navigationTitle(tr("Weekly plan", "Ukeplan"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $draft.enabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Runs by itself", "Går av seg selv"))
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(tr("A new challenge starts every week, and everyone is told.",
                            "En ny utfordring starter hver uke, og alle får beskjed."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            if draft.enabled {
                Divider()
                HStack {
                    Text(tr("Starts every", "Starter hver"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 4)
                    Picker(tr("Weekday", "Ukedag"), selection: $draft.weekday) {
                        ForEach(1...7, id: \.self) { day in
                            Text(weekdays[day - 1]).tag(day)
                        }
                    }
                    .labelsHidden()
                    DatePicker(tr("Time", "Klokkeslett"), selection: time, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                Divider()
                Stepper(value: $draft.durationDays, in: 1...7) {
                    Text(draft.durationDays == 1 ? tr("Lasts 1 day", "Varer i 1 dag")
                         : tr("Lasts \(draft.durationDays) days", "Varer i \(draft.durationDays) dager"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                Divider()
                Toggle(isOn: $draft.repeats) {
                    Text(tr("Start over when the list is done", "Start på nytt når listen er ferdig"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
            }
        }
        .padding(16)
        .athlthPlanCard(radius: 24)
    }

    private var queueCard: some View {
        let dates = starts(draft.items.count)
        return VStack(alignment: .leading, spacing: 12) {
            Text(tr("Coming weeks", "Ukene fremover"))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if draft.items.isEmpty {
                Text(tr("Add challenges in the order you want them, or let ATHLTH suggest the next eight weeks.",
                        "Legg inn utfordringer i den rekkefølgen dere vil, eller la ATHLTH foreslå de neste åtte ukene."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(draft.items.enumerated()), id: \.element.id) { index, item in
                row(item, date: dates.indices.contains(index) ? dates[index] : nil, index: index)
                if index < draft.items.count - 1 { Divider() }
            }
            if draft.items.count < Self.filled {
                action(draft.items.isEmpty ? tr("Suggest eight weeks", "Foreslå åtte uker")
                       : tr("Fill up to eight weeks", "Fyll opp til åtte uker"), symbol: "wand.and.stars", filled: true) {
                    let all = starts(Self.filled)
                    draft.items += ATHLTHClubWeeklySuggestion.series(
                        starts: Array(all.dropFirst(draft.items.count)), people: people, already: draft.items)
                }
            }
            if draft.items.count < ATHLTHClubWeeklyPlanDraft.limit {
                HStack(spacing: 10) {
                    action(tr("Choose idea", "Velg forslag"), symbol: "lightbulb", filled: false, run: onPick)
                    action(tr("Build one", "Bygg egen"), symbol: "slider.horizontal.3", filled: false, run: onBuild)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func action(_ title: String, symbol: String, filled: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(filled ? Color.white : theme.emerald)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(filled ? theme.emerald : theme.emerald.opacity(0.08), in: .rect(cornerRadius: 15))
                .contentShape(.rect(cornerRadius: 15))
        }
        .buttonStyle(.plain)
    }

    private func row(_ item: ATHLTHClubWeeklyItem, date: Date?, index: Int) -> some View {
        HStack(spacing: 12) {
            Button { onEdit(item) } label: {
                HStack(spacing: 12) {
                    Group {
                        if let image = item.artwork?.resolvedThumbnailUIImage {
                            Image(uiImage: image).resizable().scaledToFill().athlthBoundedFill()
                        } else {
                            theme.gradient
                        }
                    }
                    .frame(width: 58, height: 58)
                    .clipShape(.rect(cornerRadius: 14))
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        if draft.enabled, let date {
                            Text(ATHLTHClubWeeklyCalendar.text(date, zone: draft.zone))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.emerald)
                        }
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(2)
                        Text(ATHLTHClubWeeklyGoal.text(item.target, metric: item.metric))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Menu {
                Button(tr("Change", "Endre"), systemImage: "pencil") { onEdit(item) }
                if index > 0 {
                    Button(tr("Move up", "Flytt opp"), systemImage: "arrow.up") {
                        withAnimation(.easeOut(duration: 0.2)) { draft.move(item.id, by: -1) }
                    }
                }
                if index < draft.items.count - 1 {
                    Button(tr("Move down", "Flytt ned"), systemImage: "arrow.down") {
                        withAnimation(.easeOut(duration: 0.2)) { draft.move(item.id, by: 1) }
                    }
                }
                Button(tr("Remove", "Fjern"), systemImage: "trash", role: .destructive) {
                    withAnimation(.easeOut(duration: 0.2)) { draft.items.removeAll { $0.id == item.id } }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(tr("Options for \(item.title)", "Valg for \(item.title)"))
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        failed = false
        Task {
            let done = await onSave()
            failed = !done
            savedNow = done
            saving = false
        }
    }
}
