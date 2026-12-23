import SwiftUI
import UIKit
import Photos
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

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
            if background == .photo, let photo {
                Image(uiImage: photo).resizable().scaledToFill()
                    .frame(width: 360, height: height).clipped()
                Color.black.opacity(0.28)
            } else if background != .transparent {
                background.color
            }
            VStack(spacing: 12) {
                ATHLTHShareOfficialBrand(ink: ink.color)
                if let trophy = payload.trophy {
                    ATHLTHTrophyCoreView(trophy: trophy, size: 104)
                } else {
                    Image(systemName: payload.icon)
                        .font(.system(size: 38, weight: .medium))
                        .frame(width: 76, height: 76)
                        .background(ink.color.opacity(0.13), in: Circle())
                        .overlay { Circle().strokeBorder(ink.color.opacity(0.42), lineWidth: 1) }
                }
                Text(payload.kindLabel.uppercased())
                    .font(.caption.weight(.semibold)).tracking(2)
                Text(payload.title).font(.system(size: 22, weight: .semibold, design: .serif))
                    .lineLimit(2).minimumScaleFactor(0.65)
                Text(payload.value).font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit().lineLimit(2).minimumScaleFactor(0.44)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ink.color)
            .padding(25)
            .frame(width: 360)
        }
        .frame(width: 360, height: height)
        .clipped()
    }
}

struct ATHLTHAwardShareView: View {
    let payload: ATHLTHAwardSharePayload
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var background: ATHLTHWorkoutShareBackground = .transparent
    @State private var ink: ATHLTHWorkoutShareInk = .light
    @State private var photo: UIImage?
    @State private var photoSelection: PhotosPickerItem?
    @State private var showingFriends = false
    @State private var exported: Export?
    @State private var busy = false
    @State private var notice: String?

    private struct Export: Identifiable {
        let id = UUID()
        let image: UIImage
    }
    private var allowed: Bool {
        session.signedIn && session.profile.userID == payload.owner && payload.isShareable
    }
    private var height: CGFloat { background == .transparent ? 420 : 640 }
    private var artwork: ATHLTHAwardShareArtwork {
        .init(payload: payload, ink: ink, background: background, photo: photo, height: height)
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        ScrollView {
            if allowed {
                VStack(spacing: 16) {
                    artwork
                        .scaleEffect(0.76)
                        .frame(width: 274, height: height * 0.76)
                        .background(ink == .light ? Color(red: 0.13, green: 0.19, blue: 0.26) : Color(red: 0.91, green: 0.93, blue: 0.95))
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .accessibilityElement(children: .combine)
                    Picker(tr("Background", "Bakgrunn"), selection: $background) {
                        ForEach([ATHLTHWorkoutShareBackground.transparent, .midnight, .ivory]) { option in
                            Text(option.title).tag(option)
                        }
                        if photo != nil { Text(tr("Photo", "Bilde")).tag(ATHLTHWorkoutShareBackground.photo) }
                    }.pickerStyle(.segmented)
                    PhotosPicker(selection: $photoSelection, matching: .images) {
                        Label(tr("Choose photo", "Velg bakgrunnsbilde"), systemImage: "photo")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered)
                    Picker(tr("Text color", "Tekstfarge"), selection: $ink) {
                        ForEach(ATHLTHWorkoutShareInk.allCases) { option in Text(option.title).tag(option) }
                    }.pickerStyle(.segmented)
                    HStack(spacing: 8) {
                        action("Instagram", "camera") { Task { await send(to: .instagram) } }
                        action("Snapchat", "camera.fill") { Task { await send(to: .snapchat) } }
                        action(tr("Other", "Andre"), "square.and.arrow.up") { shareImage() }
                    }
                    HStack(spacing: 8) {
                        action(tr("Copy", "Kopier"), "doc.on.doc") { copyImage() }
                        action(tr("Save image", "Lagre bilde"), "arrow.down.to.line") { Task { await saveImage() } }
                    }
                    Button { showingFriends = true } label: {
                        Label(tr("Send to a friend", "Send til en venn"), systemImage: "paperplane.fill")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent).tint(ATHLTHTheme.accent)
                    if let notice {
                        Text(notice).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                .disabled(busy)
                .padding(16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .background(ATHLTHTheme.canvasTop.ignoresSafeArea())
        .navigationTitle(payload.isGhostRace ? tr("Share result", "Del resultatet") : tr("Share achievement", "Del utmerkelse"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
        .sheet(item: $exported) { item in
            if allowed { ATHLTHWorkoutPNGActivitySheet(image: item.image) }
        }
        .sheet(isPresented: $showingFriends) {
            if allowed { ATHLTHAwardFriendShareView(payload: payload) }
        }
        .onChange(of: allowed) { _, valid in
            if !valid { exported = nil; showingFriends = false; photo = nil; dismiss() }
        }
        .onChange(of: background) { _, next in
            if next == .ivory { ink = .midnight }
            if next == .midnight || next == .photo { ink = .light }
        }
        .task(id: photoSelection) {
            guard allowed, let photoSelection,
                  let data = try? await photoSelection.loadTransferable(type: Data.self),
                  !Task.isCancelled, photoSelection == self.photoSelection, allowed else { return }
            // Downsample the user's selected photo before using it in the share canvas.
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1600
                  ] as CFDictionary) else { notice = tr("Could not open image.", "Kunne ikke åpne bildet."); return }
            photo = UIImage(cgImage: thumbnail)
            background = .photo
        }
    }

    private func action(_ title: String, _ icon: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(ATHLTHTheme.primaryText)
        }.buttonStyle(.plain)
    }

    @MainActor private func png() -> Data? {
        guard allowed else { return nil }
        let renderer = ImageRenderer(content: artwork.environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
        renderer.scale = 3
        renderer.isOpaque = background != .transparent
        return renderer.uiImage?.pngData()
    }

    @MainActor private func shareImage() {
        guard let data = png(), let image = UIImage(data: data) else {
            notice = tr("Could not create the image.", "Kunne ikke lage bildet."); return
        }
        exported = .init(image: image)
    }

    @MainActor private func copyImage() {
        guard let data = png() else { return }
        UIPasteboard.general.setItems([[UTType.png.identifier: data]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(900)])
        notice = tr("Image copied.", "Bildet er kopiert.")
    }

    @MainActor private func saveImage() async {
        guard !busy, let data = png() else { return }
        busy = true; defer { busy = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard allowed, !Task.isCancelled else { return }
        guard status == .authorized || status == .limited else {
            notice = tr("Allow photo access in Settings.", "Tillat bildelagring i Innstillinger."); return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
            if allowed { notice = tr("Image saved.", "Bildet er lagret.") }
        } catch { if allowed { notice = tr("Could not save image.", "Kunne ikke lagre bildet.") } }
    }

    @MainActor private func send(to platform: ATHLTHStoryPlatform) async {
        guard !busy, allowed else { return }
        guard let clientID = platform.configuredID, let original = png() else { shareImage(); return }
        busy = true; defer { busy = false }
        let format: ATHLTHWorkoutShareFormat = background == .transparent ? .sticker : .story
        var data = original
        if platform == .snapchat && format == .sticker {
            guard let resized = ATHLTHStoryTransfer.snapStickerPNG(original) else { shareImage(); return }
            data = resized
        }
        let transfer = ATHLTHStoryTransfer(platform: platform, clientID: clientID,
            format: format, png: data, stickerWidth: 206, stickerHeight: 240, ink: ink)
        guard let initialURL = transfer.destinationURL(), UIApplication.shared.canOpenURL(initialURL),
              allowed, !Task.isCancelled else { shareImage(); return }
        let pasteboard = UIPasteboard.general
        pasteboard.setItems([transfer.pasteboardItem], options: [.localOnly: true,
            .expirationDate: Date().addingTimeInterval(300)])
        let changeCount = pasteboard.changeCount
        let opened: Bool
        if let url = transfer.destinationURL(changeCount: changeCount) {
            opened = await UIApplication.shared.open(url)
        } else { opened = false }
        if !opened {
            if pasteboard.changeCount == changeCount { pasteboard.setItems([], options: [:]) }
            if allowed { shareImage() }
        }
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
