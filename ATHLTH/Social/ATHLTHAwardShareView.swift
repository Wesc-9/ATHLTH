import SwiftUI
import UIKit
import PhotosUI

/// A minimal, explicit sharing snapshot. No raw health records, goal data,
/// workout routes or identifiers enter the rendered image or message.
struct ATHLTHAwardSharePayload: Identifiable {
    let id = UUID()
    let owner: UUID
    let title: String
    let value: String
    let icon: String
    let kindLabel: String
    let trophy: TrophyProgressItem?
    var details: String? = nil

    static func record(owner: UUID, kind: ProfileFeaturedRecordKind, value: String) -> Self {
        .init(owner: owner, title: kind.title, value: value, icon: kind.icon,
              kindLabel: ATHLTHLocalization.choose(english: "Personal record", norwegian: "Personlig rekord"), trophy: nil)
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
    var isGhostRace: Bool { kindLabel == Self.ghostLabel }

    var isShareable: Bool {
        if let trophy { return trophy.isUnlocked && !trophy.isPrivateGoalAward }
        return !value.isEmpty && value != "—" && value != "-"
    }

    var message: String {
        let symbol = isGhostRace ? "🏁" : "🏅"
        let text = "\(symbol) ATHLTH · \(kindLabel)\n\(title) · \(value)"
        guard let details else { return text }
        return "\(text)\n\n\(details)"
    }
}

private struct ATHLTHAwardShareArtwork: View {
    let payload: ATHLTHAwardSharePayload
    let ink: ATHLTHWorkoutShareInk
    let background: ATHLTHWorkoutShareBackground
    let photo: UIImage?
    let height: CGFloat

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
            VStack(spacing: 14) {
                ATHLTHShareOfficialBrand(ink: ink.color)
                if let trophy = payload.trophy {
                    ATHLTHTrophyCoreView(trophy: trophy, size: 124)
                } else {
                    Image(systemName: payload.icon)
                        .font(.system(size: 40, weight: .medium))
                        .frame(width: 84, height: 84)
                        .background(ink.color.opacity(0.13), in: Circle())
                        .overlay { Circle().strokeBorder(ink.color.opacity(0.42), lineWidth: 1) }
                }
                Text(payload.kindLabel.uppercased())
                    .font(.system(size: 12, weight: .semibold)).tracking(2).opacity(0.85)
                Text(payload.value).font(.system(size: 46, weight: .semibold)).tracking(-1)
                    .monospacedDigit().lineLimit(2).minimumScaleFactor(0.4)
                Text(payload.title).font(.system(size: 19, weight: .medium))
                    .lineLimit(2).minimumScaleFactor(0.65)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ink.color)
            .padding(.horizontal, 26)
            .frame(width: 360)
        }
        .frame(width: 360, height: height)
        .clipped()
    }
}

/// The same page as for workouts: a large preview, one card and the same
/// destinations.
struct ATHLTHAwardShareView: View {
    let payload: ATHLTHAwardSharePayload
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var background: ATHLTHWorkoutShareBackground = .transparent
    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var photo: ATHLTHSharePhoto?
    @State private var photoSelection: PhotosPickerItem?
    @State private var photoLoading = false
    @State private var showingPhotoPicker = false
    @State private var showingFriends = false
    @State private var exported: Export?
    @State private var working: String?
    @State private var notice: String?

    private struct Export: Identifiable {
        let id = UUID()
        let image: UIImage
    }
    private var allowed: Bool {
        session.signedIn && session.profile.userID == payload.owner && payload.isShareable
    }
    private var busy: Bool { working != nil || photoLoading || exported != nil }
    /// A clear image is trimmed; the others fill a whole story.
    private var exportHeight: CGFloat { background == .transparent ? 420 : 640 }

    private func artwork(height: CGFloat, photo: UIImage?) -> ATHLTHAwardShareArtwork {
        .init(payload: payload, ink: ink, background: background, photo: photo, height: height)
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
            ATHLTHShareDestinationBar(working: working, disabled: busy || !allowed,
                                      onPlatform: shareDirectly, onMore: shareElsewhere)
        }
        .navigationTitle(payload.isGhostRace ? tr("Share result", "Del resultatet") : tr("Share achievement", "Del utmerkelse"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoSelection, matching: .images)
        .task(id: photoSelection) { await loadPhoto() }
        .sensoryFeedback(.selection, trigger: [background.rawValue, ink.rawValue])
        .sheet(item: $exported) { item in
            if allowed { ATHLTHWorkoutPNGActivitySheet(image: item.image) }
        }
        .sheet(isPresented: $showingFriends) {
            if allowed { ATHLTHAwardFriendShareView(payload: payload) }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) { notice = nil }
        }
        .onChange(of: allowed) { _, valid in
            if !valid { exported = nil; showingFriends = false; photo = nil; dismiss() }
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
        VStack(spacing: 8) {
            ATHLTHShareBackgroundTiles(options: [.transparent, .photo, .midnight, .ivory], selection: background,
                photo: photo?.preview, photoLoading: photoLoading, onChoose: choose)
            separator.padding(.top, 4)
            ATHLTHShareInkButtons(ink: $ink, background: background)
            separator
            Button { showingFriends = true } label: {
                HStack(spacing: 8) {
                    Text(tr("Send to a friend", "Send til en venn"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 6)
                    Image(systemName: "paperplane.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8).allowsHitTesting(false)
        }
    }

    private var separator: some View {
        Rectangle().fill(ATHLTHPlanDesign.outline.opacity(0.7)).frame(height: 0.7)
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
        if allowed { exported = .init(image: image) }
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

private struct ATHLTHAwardFriendShareView: View {
    let payload: ATHLTHAwardSharePayload
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @Environment(\.dismiss) private var dismiss
    @State private var recipient: UUID?
    @State private var query = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    private var allowed: Bool {
        session.signedIn && session.profile.userID == payload.owner && social.currentUserID == payload.owner && payload.isShareable
    }
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var friends: [SocialProfileCard] {
        guard allowed else { return [] }
        return social.mutualFollows.filter { person in
            social.relationshipState(with: person.userID) != .blocked &&
            (query.isEmpty || person.resolvedName.localizedCaseInsensitiveContains(query) ||
             person.usernameLabel.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(payload.message).font(.headline)
                }
                if sent {
                    Label(tr("Sent to inbox", "Sendt til innboks"), systemImage: "checkmark.circle.fill")
                } else {
                    Section(tr("Choose friend", "Velg venn")) {
                        ForEach(friends) { person in
                            Button { recipient = person.userID } label: {
                                HStack {
                                    SocialAvatar(profile: person, size: 40)
                                    Text(person.resolvedName)
                                    Spacer()
                                    Image(systemName: recipient == person.userID ? "checkmark.circle.fill" : "circle")
                                }.foregroundStyle(ATHLTHTheme.primaryText)
                            }.buttonStyle(.plain)
                        }
                        if friends.isEmpty { Text(tr("No matching friends", "Ingen venner funnet")).foregroundStyle(.secondary) }
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .searchable(text: $query)
            .navigationTitle(tr("Send to a friend", "Send til en venn"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Close", "Lukk")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sent ? tr("Done", "Ferdig") : tr("Send", "Send")) {
                        if sent { dismiss() } else { Task { await send() } }
                    }.disabled(!sent && (recipient == nil || sending || !allowed))
                }
            }
            .onChange(of: allowed) { _, valid in if !valid { dismiss() } }
            .onChange(of: query) { _, _ in recipient = nil }
        }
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
