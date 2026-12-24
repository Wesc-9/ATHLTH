import PhotosUI
import SwiftUI

/// Choose the profile header. The preview at the top is drawn with the same
/// shade as the profile, so a change is seen before the sheet is closed.
struct ATHLTHProfileHeaderPickerView: View {
    @Environment(\.dismiss) private var dismiss

    let name: String
    let username: String
    let avatarURL: URL?
    let currentArtwork: String
    let customImageURL: URL?
    @Binding var selectedPhoto: PhotosPickerItem?
    @Binding var dimStrength: Double
    let isUpdating: Bool
    let errorMessage: String?
    let onSelectArtwork: (String) -> Void
    let onDimStrengthCommit: (Double) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 12) {
                        preview
                        dimControl
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    photoButton
                    artworkGrid
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .navigationTitle(ATHLTHLocalization.choose(english: "Profile header", norwegian: "Profilheader"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                }
            }
        }
    }

    private var preview: some View {
        ZStack(alignment: .bottomLeading) {
            headerImage
                .athlthBoundedFill()
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .clipped()
            Color.black.opacity(min(max(dimStrength, 0), 0.45))
            ATHLTHProfileHeroContrast()
            HStack(spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    if !username.isEmpty {
                        Text("@\(username)").font(.footnote).opacity(0.94).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(16)
        }
        .frame(height: 190)
        .overlay {
            if isUpdating {
                ProgressView().tint(.white)
                    .padding(12)
                    .background(.black.opacity(0.45), in: Circle())
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Preview of your header", norwegian: "Forhåndsvisning av headeren din"))
    }

    @ViewBuilder
    private var headerImage: some View {
        if let customImageURL {
            ATHLTHStorageImage(url: customImageURL, maxPixelSize: 1200) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: Image(currentArtwork).resizable().scaledToFill()
                }
            }
        } else {
            Image(currentArtwork).resizable().scaledToFill()
        }
    }

    private var avatar: some View {
        Group {
            if let avatarURL {
                ATHLTHStorageImage(url: avatarURL, maxPixelSize: 180) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: avatarSymbol
                    }
                }
            } else {
                avatarSymbol
            }
        }
        .frame(width: 54, height: 54)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(.white.opacity(0.95), lineWidth: 2) }
    }

    private var avatarSymbol: some View {
        Circle().fill(ATHLTHTheme.accentSoft)
            .overlay { Image(systemName: "person.fill").font(.title3).foregroundStyle(ATHLTHTheme.accentDeep) }
    }

    private var dimControl: some View {
        HStack(spacing: 12) {
            Image(systemName: "sun.max").accessibilityHidden(true)
            Slider(
                value: Binding(get: { dimStrength }, set: { dimStrength = min(max($0, 0), 0.45) }),
                in: 0...0.45,
                step: 0.05,
                onEditingChanged: { editing in
                    if !editing { onDimStrengthCommit(dimStrength) }
                }
            )
            .tint(ATHLTHTheme.accentDeep)
            .disabled(isUpdating)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Dim profile header", norwegian: "Demp profilheader"))
            Image(systemName: "moon").accessibilityHidden(true)
        }
        .font(.footnote)
        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        .padding(.horizontal, 4)
    }

    private var photoButton: some View {
        PhotosPicker(selection: $selectedPhoto, matching: .images) {
            HStack(spacing: 12) {
                Image(systemName: "photo.badge.plus")
                    .font(.body.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 40, height: 40)
                    .background(ATHLTHPlanDesign.accentInk.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(english: "Use your own photo", norwegian: "Bruk eget bilde"))
                        .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(
                        english: "You adjust the crop first. The photo is safety checked before others see it.",
                        norwegian: "Du justerer utsnittet først. Bildet sikkerhetssjekkes før andre ser det."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: customImageURL == nil ? "chevron.right" : "checkmark.circle.fill")
                    .font(customImageURL == nil ? .caption.weight(.semibold) : .body)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .padding(13)
            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.14), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isUpdating)
    }

    private var artworkGrid: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(ATHLTHLocalization.choose(english: "ATHLTH images", norwegian: "ATHLTH-bilder"))
                .font(.athlthProfileCardTitle)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(ATHLTHProfileHeaderArtwork.choices, id: \.self) { artwork in
                    tile(artwork)
                }
            }
        }
    }

    private func tile(_ artwork: String) -> some View {
        let selected = customImageURL == nil && currentArtwork == artwork
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            guard !selected else { return }
            onSelectArtwork(artwork)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(artwork)
                    .resizable()
                    .scaledToFill()
                    .athlthBoundedFill()
                    .frame(height: 96)
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(
                            selected ? ATHLTHTrainDesign.gold : ATHLTHPlanDesign.accentInk.opacity(0.10),
                            lineWidth: selected ? 3 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(width: 24, height: 24)
                                .background(ATHLTHTrainDesign.gold, in: Circle())
                                .padding(9)
                        }
                    }
                Text(ATHLTHProfileHeaderArtwork.title(artwork))
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .padding(.leading, 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isUpdating)
        .accessibilityLabel(ATHLTHProfileHeaderArtwork.title(artwork))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
