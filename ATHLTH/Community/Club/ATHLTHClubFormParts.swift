import PhotosUI
import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

// The parts that the club's forms are built of: club settings, a club session,
// and every place where a club chooses a picture.

// MARK: - Picture

/// Which picture a form holds, compared with the one already saved.
enum ATHLTHClubCoverChoice {
    /// A new upload, or another ATHLTH picture than the saved one.
    static func isChanged(imageData: Data?, artwork: ATHLTHStandardArtwork?, saved: String?) -> Bool {
        imageData != nil || (artwork != nil && artwork != ATHLTHStandardArtwork(reference: saved))
    }
}

/// «Last opp eget», and what can be done with the picture that is there.
struct ATHLTHClubCoverControls: View {
    @Binding var imageData: Data?
    @Binding var artwork: ATHLTHStandardArtwork?
    var savedReference: String?
    var onRemoveSaved: (() -> Void)?

    @State private var photo: PhotosPickerItem?
    @State private var cropRequest: CommunityImageCropRequest?
    @State private var failure: String?

    private var isChanged: Bool {
        ATHLTHClubCoverChoice.isChanged(imageData: imageData, artwork: artwork, saved: savedReference)
    }

    var body: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photo, matching: .images) {
                Text(tr("Upload your own", "Last opp eget"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(.black.opacity(0.52), in: Capsule())
            }
            .buttonStyle(.plain)

            if isChanged || (savedReference != nil && onRemoveSaved != nil) {
                Menu {
                    if let imageData, let image = UIImage(data: imageData) {
                        Button(tr("Adjust picture", "Juster bildet"), systemImage: "crop") {
                            cropRequest = CommunityImageCropRequest(image: image, target: .wideCover)
                        }
                    }
                    if isChanged {
                        Button(savedReference == nil ? tr("Remove picture", "Fjern bildet") : tr("Undo new picture", "Angre nytt bilde"),
                               systemImage: savedReference == nil ? "trash" : "arrow.counterclockwise") {
                            imageData = nil
                            artwork = ATHLTHStandardArtwork(reference: savedReference)
                        }
                    } else if let onRemoveSaved {
                        Button(tr("Remove picture", "Fjern bildet"), systemImage: "trash", role: .destructive, action: onRemoveSaved)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.52), in: Circle())
                }
                .accessibilityLabel(tr("Cover picture options", "Valg for toppbildet"))
            }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await prepare(item) }
        }
        .fullScreenCover(item: $cropRequest) { request in
            CommunityImageCropEditor(request: request) { cropped in
                imageData = cropped
                artwork = nil
            }
        }
        .alert(tr("Could not use the picture", "Kunne ikke bruke bildet"),
               isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func prepare(_ item: PhotosPickerItem) async {
        defer { photo = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let prepared = await CommunityImageProcessor.prepareJPEG(data, maxPixelSize: 2_400, quality: 0.92),
                  let image = UIImage(data: prepared) else {
                failure = tr("ATHLTH could not prepare that picture. Try another photo.",
                             "ATHLTH klarte ikke å klargjøre bildet. Prøv et annet.")
                return
            }
            cropRequest = CommunityImageCropRequest(image: image, target: .wideCover)
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// ATHLTH's own pictures, folded away until they are wanted.
struct ATHLTHClubArtworkMenu: View {
    let theme: CommunityClubTheme
    @Binding var selection: ATHLTHStandardArtwork?
    @State private var isOpen = false

    var body: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "photo")
                    Text(tr("ATHLTH pictures", "ATHLTH-bilder"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let selection {
                        Text(CommunityClubArtworkNames.title(for: selection))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(theme.mint, in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-club-artwork-menu")

            if isOpen {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(CommunityClubArtworkNames.order) { artwork in tile(artwork) }
                }
            }
        }
    }

    private func tile(_ artwork: ATHLTHStandardArtwork) -> some View {
        let selected = selection == artwork
        return Button { selection = artwork } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .frame(height: 62)
                    .overlay {
                        if let image = artwork.resolvedThumbnailUIImage {
                            Image(uiImage: image).resizable().scaledToFill()
                        }
                    }
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(selected ? theme.forest : .clear, lineWidth: 2.5)
                    }
                Text(CommunityClubArtworkNames.title(for: artwork))
                    .font(.caption.weight(selected ? .bold : .regular))
                    .foregroundStyle(selected ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The wide picture with its choices, and something of its own that overlaps it.
struct ATHLTHClubCoverCard<Badge: View>: View {
    let theme: CommunityClubTheme
    @Binding var imageData: Data?
    @Binding var artwork: ATHLTHStandardArtwork?
    var savedReference: String?
    /// Off where the picture is only shown.
    var allowsChange = true
    var onRemoveSaved: (() -> Void)?
    @ViewBuilder let badge: Badge

    /// Made once for each picture, not each time a letter is typed.
    @State private var uploaded: UIImage?

    var body: some View {
        VStack(spacing: 0) {
            picture
                .aspectRatio(CommunityClubCoverShape.ratio, contentMode: .fit)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if allowsChange {
                        ATHLTHClubCoverControls(imageData: $imageData, artwork: $artwork,
                                                savedReference: savedReference, onRemoveSaved: onRemoveSaved)
                            .padding(12)
                    }
                }

            badge
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)

            if allowsChange {
                ATHLTHClubArtworkMenu(theme: theme, selection: Binding(
                    get: { artwork },
                    set: { chosen in
                        artwork = chosen
                        if chosen != nil { imageData = nil }
                    }))
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
            }
        }
        .padding(.bottom, 14)
        .background(ATHLTHPlanDesign.surface)
        .clipShape(.rect(cornerRadius: 24))
        .shadow(color: theme.forest.opacity(0.07), radius: 12, y: 5)
        .onChange(of: imageData, initial: true) { _, data in uploaded = data.flatMap { UIImage(data: $0) } }
    }

    private var picture: some View {
        Group {
            if let uploaded {
                Image(uiImage: uploaded).resizable().scaledToFill()
            } else if let image = artwork?.resolvedUIImage {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let savedReference {
                ATHLTHArtworkImage(reference: savedReference, fallbackAssetName: "CommunityHero", maxPixelSize: 1200)
            } else {
                theme.gradient
            }
        }
        .athlthBoundedFill()
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

// MARK: - Rows

/// The name to the left, and what is written to the right.
struct ATHLTHClubTextRow: View {
    let title: String
    @Binding var text: String
    var prompt = tr("Add", "Legg til")
    var axis: Axis = .horizontal

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            TextField(prompt, text: $text, axis: axis)
                .lineLimit(1...4)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}

/// The name, the value, and the sign for what a tap does.
private struct ATHLTHClubValueLabel: View {
    let title: String
    let value: String
    var isPrompt = false
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(isPrompt ? .regular : .medium))
                .foregroundStyle(isPrompt ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.ink)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
            Image(systemName: symbol)
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

/// A few choices, in a menu.
struct ATHLTHClubMenuRow<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: {
            ATHLTHClubValueLabel(title: title, value: value, symbol: "chevron.up.chevron.down")
        }
        .buttonStyle(.plain)
    }
}

/// Opens a page of its own.
struct ATHLTHClubFormLinkRow: View {
    let title: String
    let value: String
    var isPrompt = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ATHLTHClubValueLabel(title: title, value: value, isPrompt: isPrompt, symbol: "chevron.right")
        }
        .buttonStyle(.plain)
    }
}

/// The filled button at the top of a form.
struct ATHLTHClubFormButton: View {
    let title: String
    let theme: CommunityClubTheme
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 34)
                .background(theme.forest, in: Capsule())
                .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}
