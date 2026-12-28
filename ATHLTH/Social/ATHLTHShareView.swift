import PhotosUI
import SwiftUI
import UIKit

/// Anything in ATHLTH that can be shared: a picture card, and optionally a
/// link, a text or content a friend can open. No raw health records, goal
/// data, workout routes or identifiers enter the rendered image or message.
struct ATHLTHSharePayload: Identifiable {
    let id = UUID()
    let owner: UUID
    let title: String
    let value: String
    let icon: String
    let kindLabel: String
    let trophy: TrophyProgressItem?
    var details: String? = nil
    /// Opens in ATHLTH for the friend who receives it.
    var draft: MessageShareDraft? = nil
    var link: URL? = nil
    /// Replaces the standard message, for example for an event.
    var text: String? = nil
    /// Content for friends only never gets a public picture.
    var friendsOnly = false
    /// A personal record is shown as its own metal piece.
    var recordKind: ProfileFeaturedRecordKind? = nil

    static func content(owner: UUID, draft: MessageShareDraft, friendsOnly: Bool = false) -> Self {
        .init(owner: owner, title: draft.subtitle ?? "", value: draft.title, icon: draft.kind.systemImage,
              kindLabel: draft.kind.localizedTitle, trophy: nil, draft: draft,
              friendsOnly: friendsOnly || draft.requiresMutualFollow)
    }

    static func profile(owner: UUID, name: String, link: ATHLTHProfileLink) -> Self {
        .init(owner: owner, title: "@ ATHLTH training app",
              value: name, icon: "person.crop.circle", kindLabel: ATHLTHLocalization.choose(english: "Profile", norwegian: "Profil"),
              trophy: nil, link: link.url, text: "ATHLTH · " + name + "\n" + link.url.absoluteString)
    }

    static func card(owner: UUID, kind: String, icon: String, value: String, title: String, text: String) -> Self {
        .init(owner: owner, title: title, value: value, icon: icon, kindLabel: kind, trophy: nil, text: text)
    }

    static func record(owner: UUID, kind: ProfileFeaturedRecordKind, value: String, details: String? = nil) -> Self {
        .init(owner: owner, title: kind.showcaseTitle, value: value, icon: kind.icon,
              kindLabel: ATHLTHLocalization.choose(english: "Personal record", norwegian: "Personlig rekord"), trophy: nil,
              details: details, recordKind: kind)
    }

    static func award(owner: UUID, trophy: TrophyProgressItem) -> Self {
        .init(owner: owner, title: trophy.title, value: trophy.stageLabel,
              icon: trophy.systemImage, kindLabel: trophy.isPrestigeTrophy ?
              ATHLTHLocalization.choose(english: "Trophy", norwegian: "Pokal") :
              ATHLTHLocalization.choose(english: "Medal", norwegian: "Medalje"), trophy: trophy)
    }

    /// Only the outcome and the gap are shared, never route or health data.
    static func ghostRace(owner: UUID, result: ATHLTHGhostFeedResult, details: String? = nil) -> Self {
        let seconds = result.gapSeconds
        let title: String
        let value: String
        switch result.outcome {
        case .ahead:
            title = ATHLTHLocalization.choose(english: "I beat the ghost", norwegian: "Jeg slo ghosten")
            value = ATHLTHLocalization.choose(english: "\(seconds) sec ahead", norwegian: "\(seconds) sek foran")
        case .behind:
            title = ATHLTHLocalization.choose(english: "The ghost won this time", norwegian: "Ghosten vant denne gangen")
            value = ATHLTHLocalization.choose(english: "\(seconds) sec behind", norwegian: "\(seconds) sek bak")
        case .tied:
            title = ATHLTHLocalization.choose(english: "Neck and neck with the ghost", norwegian: "Side om side med ghosten")
            value = ATHLTHLocalization.choose(english: "Tie", norwegian: "Uavgjort")
        case .incomplete:
            title = "Ghost Race"
            value = ""
        }
        return .init(owner: owner, title: title, value: value, icon: "flag.checkered",
                     kindLabel: ghostLabel, trophy: nil, details: details)
    }

    private static let ghostLabel = "Ghost Race"
    var isFinishedPicture: Bool { link != nil || recordKind != nil || trophy != nil }
    var isGhostRace: Bool { kindLabel == Self.ghostLabel }

    var isShareable: Bool {
        if draft != nil || link != nil { return true }
        if let trophy { return trophy.isUnlocked && !trophy.isPrivateGoalAward }
        return !value.isEmpty && value != "—" && value != "-"
    }

    var message: String {
        if let text { return text }
        let symbol = isGhostRace ? "🏁" : "🏅"
        let text = "\(symbol) ATHLTH · \(kindLabel)\n\(title) · \(value)"
        guard let details else { return text }
        return "\(text)\n\n\(details)"
    }
}

private struct ATHLTHShareArtwork: View {
    let payload: ATHLTHSharePayload
    let ink: ATHLTHWorkoutShareInk
    let background: ATHLTHWorkoutShareBackground
    let photo: UIImage?
    let height: CGFloat
    var code: UIImage? = nil

    var body: some View {
        ZStack {
            switch background {
            case .transparent, .map:
                Color.clear
            case .midnight, .ivory:
                background.gradient
            case .photo:
                ATHLTHWorkoutShareBackground.midnight.color
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: 360, height: height).clipped()
                }
                (ink == .light ? Color.black : .white).opacity(0.30)
            }
            Group {
                if let code {
                    profileCode(code)
                } else if let kind = payload.recordKind {
                    record(kind)
                } else if let trophy = payload.trophy {
                    award(label: payload.kindLabel, heading: payload.title, headingSize: 30, title: payload.value, note: nil) {
                        ATHLTHTrophyCoreView(trophy: trophy, size: 250)
                    }
                } else {
                    VStack(spacing: 14) {
                        ATHLTHShareOfficialBrand(ink: ink.color)
                        Image(systemName: payload.icon)
                            .font(.system(size: 40, weight: .medium))
                            .frame(width: 84, height: 84)
                            .background(ink.color.opacity(0.13), in: Circle())
                            .overlay { Circle().strokeBorder(ink.color.opacity(0.42), lineWidth: 1) }
                        Text(payload.kindLabel.uppercased())
                            .font(.system(size: 12, weight: .semibold)).tracking(2).opacity(0.85)
                        Text(payload.value).font(.system(size: 46, weight: .semibold)).tracking(-1)
                            .monospacedDigit().lineLimit(2).minimumScaleFactor(0.4)
                        if !payload.title.isEmpty {
                            Text(payload.title).font(.system(size: 19, weight: .medium))
                                .lineLimit(2).minimumScaleFactor(0.65)
                        }
                    }
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ink.color)
            .padding(.horizontal, 26)
            .frame(width: 360)
        }
        .frame(width: 360, height: height)
        .clipped()
    }

    /// The result and its name are struck into the piece, so only a quiet line
    /// about what it is stands below.
    private func record(_ kind: ProfileFeaturedRecordKind) -> some View {
        VStack(spacing: 0) {
            ATHLTHRecordMark(kind: kind, size: 304, value: payload.value)
                .shadow(color: .black.opacity(0.45), radius: 15, y: 11)
                .padding(.bottom, 32)
            Text(payload.kindLabel.uppercased())
                .font(.system(size: 12, weight: .semibold)).tracking(3).opacity(0.8)
            if let details = payload.details {
                Text(details).font(.system(size: 16, weight: .medium)).opacity(0.92)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.top, 8)
            }
        }
    }

    /// Medals and trophies: the piece itself is the picture.
    private func award<Piece: View>(label: String, heading: String, headingSize: CGFloat, title: String, note: String?,
                                    @ViewBuilder piece: () -> Piece) -> some View {
        VStack(spacing: 0) {
            piece().padding(.bottom, 24)
            Text(label.uppercased())
                .font(.system(size: 12, weight: .semibold)).tracking(3).opacity(0.75)
            Text(heading)
                .font(.system(size: headingSize, weight: .semibold)).tracking(-1)
                .monospacedDigit().lineLimit(2).minimumScaleFactor(0.45)
                .padding(.top, 5)
            Text(title)
                .font(.system(size: 18, weight: .medium, design: .serif))
                .lineLimit(2).minimumScaleFactor(0.65)
                .padding(.top, 3)
            if let note {
                Text(note).font(.system(size: 14, weight: .medium)).opacity(0.78)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.top, 9)
            }
        }
    }

    /// The plate carries the name of the app and the mark, so only the person
    /// is written below it. The plate may use almost the whole width.
    private func profileCode(_ code: UIImage) -> some View {
        VStack(spacing: 0) {
            Image(uiImage: code).resizable().interpolation(.high).scaledToFit()
                .frame(width: 340, height: 340)
                .shadow(color: .black.opacity(0.45), radius: 16, y: 12)
                .padding(.bottom, 30)
            Text(payload.value).font(.system(size: 34, weight: .semibold)).tracking(-0.6)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: 308)
            Text(payload.title).font(.system(size: 12, weight: .medium)).tracking(1.2).opacity(0.72)
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: 308)
                .padding(.top, 8)
        }
    }
}

/// The share menu for everything in ATHLTH, ready to present as a sheet.
struct ATHLTHShareSheet: View {
    private let payload: ATHLTHSharePayload?
    private let draft: MessageShareDraft?
    private let friendsOnly: Bool
    @EnvironmentObject private var session: AppSessionStore

    init(payload: ATHLTHSharePayload) {
        self.payload = payload
        draft = nil
        friendsOnly = false
    }

    /// Plans, workouts, exercises and routes that a friend can open.
    init(draft: MessageShareDraft, friendsOnly: Bool = false) {
        payload = nil
        self.draft = draft
        self.friendsOnly = friendsOnly
    }

    var body: some View {
        NavigationStack {
            if let payload {
                ATHLTHShareView(payload: payload)
            } else if let draft {
                ATHLTHShareView(payload: .content(owner: session.profile.userID, draft: draft, friendsOnly: friendsOnly))
            }
        }
    }
}

/// A share button that owns its own sheet.
struct ATHLTHShareButton<Content: View>: View {
    let payload: () -> ATHLTHSharePayload
    @ViewBuilder let label: Content
    @State private var shared: ATHLTHSharePayload?

    var body: some View {
        Button { shared = payload() } label: { label }
            .sheet(item: $shared) { ATHLTHShareSheet(payload: $0) }
    }
}

/// The same page as for workouts: a large preview, one card and the same
/// destinations.
struct ATHLTHShareView: View {
    let payload: ATHLTHSharePayload
    /// False when the page is opened from a list with its own back button.
    var showsDone = true
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var background: ATHLTHWorkoutShareBackground
    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var photo: ATHLTHSharePhoto?
    @State private var photoSelection: PhotosPickerItem?
    @State private var photoLoading = false
    @State private var showingPhotoPicker = false
    @State private var friend: FriendTarget?
    @State private var exported: ATHLTHShareExport?
    @State private var code: UIImage?
    @State private var working: String?
    @State private var notice: String?

    init(payload: ATHLTHSharePayload, showsDone: Bool = true) {
        self.payload = payload
        self.showsDone = showsDone
        // Every share starts as a clear layer with white text.
        _background = State(initialValue: .transparent)
    }

    private struct FriendTarget: Identifiable {
        let id = UUID()
        let person: SocialProfileCard?
    }
    private var friends: [SocialProfileCard] {
        social.mutualFollows.filter { social.relationshipState(with: $0.userID) != .blocked }
    }
    private var allowed: Bool {
        session.signedIn && session.profile.userID == payload.owner && payload.isShareable
    }
    private var busy: Bool { working != nil || photoLoading || exported != nil }
    /// A clear image is trimmed; the others fill a whole story.
    private var exportHeight: CGFloat {
        guard background == .transparent else { return 640 }
        return payload.isFinishedPicture ? 500 : 420
    }

    private func artwork(height: CGFloat, photo: UIImage?) -> ATHLTHShareArtwork {
        .init(payload: payload, ink: ink, background: background, photo: photo, height: height, code: code)
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Group {
            if allowed {
                VStack(spacing: 16) {
                    preview
                    optionsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !payload.friendsOnly {
                ATHLTHShareDestinationBar(working: working, disabled: busy || !allowed,
                                          onPlatform: shareDirectly, onMore: shareElsewhere)
            }
        }
        .navigationTitle(payload.isGhostRace ? tr("Share result", "Del resultatet")
            : payload.draft == nil && payload.link == nil && payload.text == nil ? tr("Share achievement", "Del utmerkelse")
            : tr("Share", "Del"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone { ToolbarItem(placement: .cancellationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
        }
        .task(id: payload.link) { code = payload.link.flatMap { ATHLTHShareQRCode.image($0.absoluteString) } }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoSelection, matching: .images)
        .task(id: photoSelection) { await loadPhoto() }
        .sensoryFeedback(.selection, trigger: [background.rawValue, ink.rawValue])
        .sheet(item: $exported) { item in
            if allowed { ATHLTHShareActivitySheet(export: item) }
        }
        .sheet(item: $friend) { target in
            if allowed, let draft = payload.draft {
                ATHLTHDirectShareSheet(draft: draft, mutualFollowsOnly: payload.friendsOnly, person: target.person)
            } else if allowed {
                ATHLTHShareFriendView(payload: payload, person: target.person)
            }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) { notice = nil }
        }
        .onChange(of: allowed) { _, valid in
            if !valid { exported = nil; friend = nil; photo = nil; dismiss() }
        }
    }

    private var preview: some View {
        GeometryReader { geometry in
            let factor = max(0.01, min(geometry.size.width / 360, geometry.size.height / 640))
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            artwork(height: 640, photo: photo?.preview)
                .environment(\.dynamicTypeSize, .large)
                .background {
                    if background == .transparent { ATHLTHWorkoutSharePreviewMat(lightInk: ink == .light).equatable() }
                }
                .scaleEffect(factor)
                .frame(width: 360 * factor, height: 640 * factor)
                .clipShape(shape)
                .overlay { shape.strokeBorder(ATHLTHPlanDesign.ink.opacity(0.08), lineWidth: 0.8) }
                .background { shape.fill(ATHLTHPlanDesign.surface).shadow(color: .black.opacity(0.14), radius: 16, y: 8) }
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var optionsCard: some View {
        VStack(spacing: 14) {
            friendStrip
            if !payload.friendsOnly {
                separator
                backgroundChoices
                separator
                ATHLTHShareInkButtons(ink: $ink, background: background, onDark: true)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.22), ATHLTHShareStyle.midnight],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
        }
    }

    /// Friends first: it is the only place where the content can be opened.
    private var friendStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Send to a friend", "Send til en venn").uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1.8)
                .foregroundStyle(ATHLTHShareStyle.ivory.opacity(0.55))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(friends.prefix(12)) { person in
                        Button { friend = .init(person: person) } label: {
                            friendLabel(person.resolvedName.split(separator: " ").first.map(String.init) ?? person.resolvedName) {
                                SocialAvatar(profile: person, size: 46)
                                    .overlay { Circle().strokeBorder(ATHLTHShareStyle.champagne, lineWidth: 1) }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Send to ", "Send til ") + person.resolvedName)
                    }
                    Button { friend = .init(person: nil) } label: {
                        friendLabel(friends.isEmpty ? tr("Choose", "Velg") : tr("Search", "Søk")) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(ATHLTHShareStyle.champagne)
                                .frame(width: 46, height: 46)
                                .background(Color.white.opacity(0.06), in: Circle())
                                .overlay { Circle().strokeBorder(ATHLTHShareStyle.champagne.opacity(0.6), lineWidth: 1) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Find a recipient", "Finn mottaker"))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func friendLabel<Picture: View>(_ name: String, @ViewBuilder picture: () -> Picture) -> some View {
        VStack(spacing: 5) {
            picture()
            Text(name)
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHShareStyle.ivory.opacity(0.85))
                .lineLimit(1)
                .frame(width: 56)
        }
        .contentShape(Rectangle())
    }

    private var separator: some View {
        Rectangle().fill(Color.white.opacity(0.09)).frame(height: 0.7)
    }

    /// Each choice is a small copy of the finished share.
    private var backgroundChoices: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach([ATHLTHWorkoutShareBackground.transparent, .photo, .midnight, .ivory]) { option in
                backgroundChoice(option)
            }
        }
    }

    private func backgroundChoice(_ option: ATHLTHWorkoutShareBackground) -> some View {
        let active = background == option
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let name: String
        switch option {
        case .transparent: name = tr("Clear", "Klar")
        case .photo: name = tr("Photo", "Bilde")
        default: name = option.title
        }
        return Button { choose(option) } label: {
            VStack(spacing: 8) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 112)
                    .overlay { miniature(option) }
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(active ? ATHLTHShareStyle.champagne : Color.white.opacity(0.12),
                                           lineWidth: active ? 1.8 : 0.8)
                    }
                    .shadow(color: .black.opacity(active ? 0.45 : 0), radius: 8, y: 6)
                    .offset(y: active ? -3 : 0)
                Text(name.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(active ? ATHLTHShareStyle.champagne : ATHLTHShareStyle.ivory.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(option == .photo && photoLoading)
        .animation(.easeOut(duration: 0.18), value: active)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier("athlth-share-background-" + option.rawValue)
    }

    @ViewBuilder private func miniature(_ option: ATHLTHWorkoutShareBackground) -> some View {
        if option == .photo && (photo == nil || photoLoading) {
            ZStack {
                Color.white.opacity(0.05)
                if photoLoading {
                    ProgressView().tint(ATHLTHShareStyle.champagne)
                } else {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 21, weight: .light))
                        .foregroundStyle(ATHLTHShareStyle.champagne)
                }
            }
        } else {
            let other: ATHLTHWorkoutShareInk = ink == .light ? .midnight : .light
            let shown = ink.isReadable(on: option) ? ink : other
            GeometryReader { geometry in
                let factor = max(0.01, geometry.size.width / 360)
                let height = geometry.size.height / factor
                ATHLTHShareArtwork(payload: payload, ink: shown, background: option, photo: photo?.preview,
                                   height: height, code: code)
                    .environment(\.dynamicTypeSize, .large)
                    .scaleEffect(factor)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .background {
                if option == .transparent {
                    ATHLTHWorkoutSharePreviewMat(lightInk: shown == .light, side: 7).equatable()
                }
            }
            .overlay {
                // Tapping the chosen photo picks another one.
                if option == .photo && background == .photo {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(.black.opacity(0.45), in: Circle())
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func choose(_ option: ATHLTHWorkoutShareBackground) {
        if option == .photo && (photo == nil || background == .photo) {
            showingPhotoPicker = true
            return
        }
        background = option
        if !ink.isReadable(on: option) { ink = ink == .light ? .midnight : .light }
        if option == .photo, let photo { ink = photo.suggestedInk }
    }

    @MainActor private func loadPhoto() async {
        guard let item = photoSelection else { photoLoading = false; return }
        photoLoading = true
        defer { if photoSelection == item { photoLoading = false } }
        let loaded = await ATHLTHSharePhoto.load(item)
        guard !Task.isCancelled, photoSelection == item, allowed else { return }
        guard let loaded else { notice = tr("Could not open image.", "Kunne ikke åpne bildet."); return }
        photo = loaded
        background = .photo
        ink = loaded.suggestedInk
    }

    private func renderedImage() -> UIImage? {
        guard allowed else { return nil }
        let renderer = ImageRenderer(content: artwork(height: exportHeight, photo: photo?.full)
            .environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
        renderer.scale = 3
        renderer.isOpaque = background != .transparent
        return renderer.uiImage
    }

    private func start(_ id: String, _ work: @escaping @MainActor () async -> Void) {
        guard !busy, allowed else { return }
        working = id
        Task { @MainActor in
            await Task.yield()
            await work()
            working = nil
        }
    }

    private func shareElsewhere() {
        start(ATHLTHShareDestinationBar.other) { await presentShareSheet() }
    }

    @MainActor private func presentShareSheet() async {
        guard let rendered = renderedImage(), let data = await ATHLTHStoryLauncher.encoded(rendered),
              let image = UIImage(data: data) else {
            notice = tr("Could not create the image.", "Kunne ikke lage bildet.")
            return
        }
        // A link or an event is more useful with its text beside the picture.
        guard allowed else { return }
        var items: [Any] = [image]
        if let link = payload.link { items.append(link) } else if let text = payload.text { items.append(text) }
        exported = .init(items: items)
    }

    private func shareDirectly(to platform: ATHLTHStoryPlatform) {
        start(platform.rawValue) { await openStory(in: platform) }
    }

    @MainActor private func openStory(in platform: ATHLTHStoryPlatform) async {
        guard let id = platform.configuredID else { await presentShareSheet(); return }
        guard let rendered = renderedImage() else {
            notice = tr("Could not create the image.", "Kunne ikke lage bildet.")
            return
        }
        let outcome = await ATHLTHStoryLauncher.open(platform, clientID: id, image: rendered,
            format: background == .transparent ? .sticker : .story, ink: ink, allowed: { allowed })
        notice = ATHLTHStoryLauncher.notice(outcome, platform: platform)
    }
}

private struct ATHLTHShareFriendView: View {
    let payload: ATHLTHSharePayload

    init(payload: ATHLTHSharePayload, person: SocialProfileCard? = nil) {
        self.payload = payload
        _recipient = State(initialValue: person?.userID)
        _preselected = State(initialValue: person?.userID)
    }

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @Environment(\.dismiss) private var dismiss
    @State private var recipient: UUID?
    @State private var query = ""
    /// The friend tapped on the share page stays first in the list.
    @State private var preselected: UUID?
    @State private var code: UIImage?
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    private var allowed: Bool {
        session.signedIn && session.profile.userID == payload.owner && social.currentUserID == payload.owner && payload.isShareable
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var allFriends: [SocialProfileCard] {
        guard allowed else { return [] }
        let people = social.mutualFollows.filter { social.relationshipState(with: $0.userID) != .blocked }
        return people.filter { $0.userID == preselected } + people.filter { $0.userID != preselected }
    }
    private var friends: [SocialProfileCard] {
        allFriends.filter { person in
            query.isEmpty || person.resolvedName.localizedCaseInsensitiveContains(query) ||
                person.usernameLabel.localizedCaseInsensitiveContains(query)
        }
    }
    private var chosen: SocialProfileCard? { allFriends.first { $0.userID == recipient } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    preview
                    if !sent { friendPicker }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                }
                .padding(16)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { sendBar }
            .navigationTitle(tr("Send to a friend", "Send til en venn"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Close", "Lukk")) { dismiss() } }
            }
            .task(id: payload.link) { code = payload.link.flatMap { ATHLTHShareQRCode.image($0.absoluteString) } }
            .sensoryFeedback(.selection, trigger: recipient)
            .sensoryFeedback(.success, trigger: sent)
            .onChange(of: allowed) { _, valid in if !valid { dismiss() } }
        }
    }

    /// What the friend receives: the profile card as a picture, other shares as
    /// the same words that are sent.
    private var preview: some View {
        VStack(spacing: 10) {
            if payload.link != nil {
                let factor: CGFloat = 0.5
                ATHLTHShareArtwork(payload: payload, ink: .light, background: .midnight, photo: nil,
                                   height: 500, code: code)
                    .environment(\.dynamicTypeSize, .large)
                    .scaleEffect(factor)
                    .frame(width: 360 * factor, height: 500 * factor)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(payload.value + ", " + tr("Profile card", "Profilkort"))
                Text(tr("Sent as a profile your friend can open.", "Sendes som en profil vennen din kan åpne."))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                Text(payload.message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(ATHLTHShareStyle.midnight,
                                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var friendPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Choose friend", "Velg venn"))
                .font(.system(.headline, design: .serif))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if allFriends.count > 6 {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    TextField(tr("Search friends", "Søk etter venn"), text: $query)
                        .autocorrectionDisabled()
                }
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(ATHLTHPlanDesign.surface, in: Capsule())
            }
            LazyVStack(spacing: 8) {
                ForEach(friends) { person in friendRow(person) }
            }
            if friends.isEmpty {
                Text(tr("No matching friends", "Ingen venner funnet"))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func friendRow(_ person: SocialProfileCard) -> some View {
        let active = recipient == person.userID
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button { recipient = person.userID } label: {
            HStack(spacing: 12) {
                SocialAvatar(profile: person, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.resolvedName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(person.usernameLabel).font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(active ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(ATHLTHPlanDesign.surface, in: shape)
            .overlay { shape.strokeBorder(active ? ATHLTHPlanDesign.ink : .clear, lineWidth: 1.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    private var sendBar: some View {
        let enabled = sent || (chosen != nil && !sending && allowed)
        let first = chosen.map { $0.resolvedName.split(separator: " ").first.map(String.init) ?? $0.resolvedName }
        return Button {
            if sent { dismiss() } else { Task { await send() } }
        } label: {
            HStack(spacing: 8) {
                if sending {
                    ProgressView()
                } else {
                    Image(systemName: sent ? "checkmark.circle.fill" : "paperplane.fill")
                }
                Text(sent ? tr("Sent · Done", "Sendt · Ferdig")
                     : first.map { tr("Send to ", "Send til ") + $0 } ?? tr("Choose a friend", "Velg en venn"))
                    .lineLimit(1)
            }
            .font(.headline)
            .foregroundStyle(ATHLTHPlanDesign.surface)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(ATHLTHPlanDesign.ink.opacity(enabled ? 1 : 0.35),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.canvas)
        .accessibilityIdentifier("athlth-share-send")
    }

    private func send() async {
        guard allowed, !sent, !sending, let recipient,
              social.isMutualFollow(recipient), social.relationshipState(with: recipient) != .blocked else { return }
        sending = true; defer { sending = false }
        do {
            let conversation = try await messaging.openConversation(with: recipient)
            guard allowed, !Task.isCancelled, social.isMutualFollow(recipient),
                  social.relationshipState(with: recipient) != .blocked else { return }
            sent = await messaging.send(to: recipient, conversationID: conversation, body: payload.message)
            if !sent { error = messaging.errorMessage ?? (payload.isGhostRace
                ? tr("Could not send the result.", "Kunne ikke sende resultatet.")
                : tr("Could not send achievement.", "Kunne ikke sende utmerkelsen.")) }
        } catch { if allowed { self.error = error.localizedDescription } }
    }
}
