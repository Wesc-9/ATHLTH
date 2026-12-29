import PhotosUI
import SwiftUI

/// Club settings: cover and club picture, colour, name and membership rules.
struct CommunityGroupSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore

    let group: CommunityGroupRecord

    @State private var name: String
    @State private var summary: String
    @State private var locationName: String
    @State private var visibility: String
    @State private var joinMode: String
    @State private var membersCanCreateContent: Bool
    @State private var membersVisible: Bool
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImageData: Data?
    @State private var selectedHeaderPhoto: PhotosPickerItem?
    @State private var selectedHeaderImageData: Data?
    @State private var selectedHeaderArtwork: ATHLTHStandardArtwork?
    @State private var cropRequest: CommunityImageCropRequest?
    @State private var selectedFeaturedChallengeID: UUID?
    @State private var theme: CommunityClubTheme
    @State private var showingArtwork = false
    @State private var saving = false
    @State private var saveError: String?
    @State private var showingSaveError = false
    @State private var clubExit: ATHLTHClubExit.Request?

    init(group: CommunityGroupRecord) {
        self.group = group
        _name = State(initialValue: group.name)
        _summary = State(initialValue: group.summary)
        _locationName = State(initialValue: group.locationName)
        _visibility = State(initialValue: group.visibility)
        _joinMode = State(initialValue: group.joinMode)
        _membersVisible = State(initialValue: group.membersVisible == true)
        _membersCanCreateContent = State(initialValue: group.membersCanCreateContent)
        _selectedHeaderArtwork = State(initialValue: ATHLTHStandardArtwork(reference: group.headerImageURL))
        _selectedFeaturedChallengeID = State(initialValue: group.featuredChallengeID)
        _theme = State(initialValue: group.clubTheme)
    }

    private var currentGroup: CommunityGroupRecord {
        groups.group(for: group.id) ?? group
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    coverCard
                    colourCard
                    identityCard
                    rulesCard
                    if groups.isOwner(of: currentGroup) {
                        Button(role: .destructive) {
                            clubExit = .init(club: currentGroup, mode: .delete)
                        } label: {
                            Text(ATHLTHLocalization.choose(english: "Delete club", norwegian: "Slett klubben"))
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .disabled(saving)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPremiumCanvas(accent: theme.emerald.opacity(0.14)))
            .navigationTitle(ATHLTHLocalization.choose(english: "Club settings", norwegian: "Klubbinnstillinger"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) { dismiss() }
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        Text(saving
                             ? ATHLTHLocalization.choose(english: "Saving…", norwegian: "Lagrer…")
                             : ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 34)
                            .background(theme.forest, in: Capsule())
                            .opacity(canSave ? 1 : 0.35)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                }
            }
            .onChange(of: visibility) { _, value in
                if value == "private" && joinMode == "open" { joinMode = "invite_only" }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await prepare(item, for: .clubImage) }
            }
            .onChange(of: selectedHeaderPhoto) { _, item in
                guard let item else { return }
                Task { await prepare(item, for: .wideCover) }
            }
            .fullScreenCover(item: $cropRequest) { request in
                CommunityImageCropEditor(request: request) { croppedData in
                    switch request.target {
                    case .clubImage:
                        selectedImageData = croppedData
                    case .wideCover:
                        selectedHeaderImageData = croppedData
                        selectedHeaderArtwork = nil
                    }
                }
            }
            .alert(
                ATHLTHLocalization.choose(english: "Could not save the club", norwegian: "Kunne ikke lagre klubben"),
                isPresented: $showingSaveError
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
            .athlthClubExitSheet($clubExit)
        }
        .athlthClosesWhenClubExits(group.id)
    }

    // MARK: - Cover and club picture

    private var coverCard: some View {
        VStack(spacing: 0) {
            coverImage
                .aspectRatio(CommunityClubCoverShape.ratio, contentMode: .fit)
                .clipped()
                .overlay(alignment: .topTrailing) { coverControls }

            HStack(alignment: .top) {
                clubPicturePicker
                    .padding(.top, -34)
                Spacer()
            }
            .padding(.horizontal, 16)

            artworkMenu
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 14)
        }
        .background(ATHLTHPlanDesign.surface)
        .clipShape(.rect(cornerRadius: 24))
        .shadow(color: theme.forest.opacity(0.07), radius: 12, y: 5)
    }

    private var coverImage: some View {
        Group {
            if let data = selectedHeaderImageData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let image = selectedHeaderArtwork?.resolvedUIImage {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let value = currentGroup.headerImageURL {
                ATHLTHArtworkImage(reference: value, fallbackAssetName: "CommunityHero", maxPixelSize: 1200)
            } else {
                theme.gradient
            }
        }
        .athlthBoundedFill()
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var coverControls: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $selectedHeaderPhoto, matching: .images) {
                Text(ATHLTHLocalization.choose(english: "Upload your own", norwegian: "Last opp eget"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(.black.opacity(0.52), in: Capsule())
            }
            .buttonStyle(.plain)

            if selectedHeaderImageData != nil || currentGroup.headerImageURL != nil {
                Menu {
                    if let data = selectedHeaderImageData, let image = UIImage(data: data) {
                        Button(ATHLTHLocalization.choose(english: "Adjust picture", norwegian: "Juster bildet"),
                               systemImage: "crop") {
                            cropRequest = CommunityImageCropRequest(image: image, target: .wideCover)
                        }
                    }
                    if selectedHeaderImageData != nil {
                        Button(ATHLTHLocalization.choose(english: "Undo new picture", norwegian: "Angre nytt bilde"),
                               systemImage: "arrow.counterclockwise") {
                            selectedHeaderImageData = nil
                            selectedHeaderPhoto = nil
                            selectedHeaderArtwork = ATHLTHStandardArtwork(reference: currentGroup.headerImageURL)
                        }
                    } else {
                        Button(ATHLTHLocalization.choose(english: "Remove picture", norwegian: "Fjern bildet"),
                               systemImage: "trash", role: .destructive) {
                            Task { await removeCover() }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.52), in: Circle())
                }
                .disabled(saving)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Cover picture options", norwegian: "Valg for toppbildet"))
            }
        }
        .padding(12)
    }

    private var clubPicturePicker: some View {
        PhotosPicker(selection: $selectedPhoto, matching: .images) {
            clubPicture
                .frame(width: 72, height: 72)
                .clipShape(.rect(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white, lineWidth: 3) }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(theme.emerald, in: Circle())
                        .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                        .offset(x: 5, y: 5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Change club picture", norwegian: "Bytt klubbilde"))
    }

    private var clubPicture: some View {
        Group {
            if let data = selectedImageData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let value = currentGroup.imageURL, let url = URL(string: value) {
                ATHLTHStorageImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: clubPicturePlaceholder
                    }
                }
            } else {
                clubPicturePlaceholder
            }
        }
    }

    private var clubPicturePlaceholder: some View {
        Image(systemName: "person.3.fill")
            .font(.title2)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.gradient)
    }

    // MARK: - ATHLTH pictures

    private var artworkMenu: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { showingArtwork.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "photo")
                    Text(ATHLTHLocalization.choose(english: "ATHLTH pictures", norwegian: "ATHLTH-bilder"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let selectedHeaderArtwork {
                        Text(CommunityClubArtworkNames.title(for: selectedHeaderArtwork))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Image(systemName: showingArtwork ? "chevron.up" : "chevron.down")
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

            if showingArtwork {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(CommunityClubArtworkNames.order) { artwork in
                        artworkTile(artwork)
                    }
                }
            }
        }
    }

    private func artworkTile(_ artwork: ATHLTHStandardArtwork) -> some View {
        let selected = selectedHeaderArtwork == artwork
        return Button {
            selectedHeaderArtwork = artwork
            selectedHeaderPhoto = nil
            selectedHeaderImageData = nil
        } label: {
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

    // MARK: - Colour

    private var colourCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ATHLTHLocalization.choose(english: "Club colour", norwegian: "Klubbfarge"))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 12) {
                ForEach(CommunityClubTheme.allCases) { option in
                    colourSwatch(option)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }

    private func colourSwatch(_ option: CommunityClubTheme) -> some View {
        let selected = theme == option
        return Button {
            withAnimation(.easeOut(duration: 0.14)) { theme = option }
        } label: {
            VStack(spacing: 6) {
                Circle()
                    .fill(option.swatch)
                    .frame(width: 40, height: 40)
                    .overlay { Circle().strokeBorder(ATHLTHPlanDesign.ink.opacity(0.14), lineWidth: 1) }
                    .padding(4)
                    .overlay { Circle().strokeBorder(selected ? ATHLTHPlanDesign.ink : .clear, lineWidth: 2) }
                Text(option.title)
                    .font(.caption2.weight(selected ? .bold : .medium))
                    .foregroundStyle(selected ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Name and description

    private var identityCard: some View {
        VStack(spacing: 0) {
            textRow(ATHLTHLocalization.choose(english: "Name", norwegian: "Navn"), text: $name)
            Divider()
            textRow(ATHLTHLocalization.choose(english: "Location", norwegian: "Sted"), text: $locationName)
                .textContentType(.location)
            Divider()
            textRow(ATHLTHLocalization.choose(english: "Description", norwegian: "Beskrivelse"),
                    text: $summary, axis: .vertical)
        }
        .padding(.horizontal, 16)
        .athlthPlanCard(radius: 24)
    }

    private func textRow(_ title: String, text: Binding<String>, axis: Axis = .horizontal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            TextField(ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"), text: text, axis: axis)
                .lineLimit(1...4)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }

    // MARK: - Rules

    private var rulesCard: some View {
        VStack(spacing: 0) {
            menuRow(ATHLTHLocalization.choose(english: "Visibility", norwegian: "Synlighet"),
                    value: visibilityTitle(visibility)) {
                Picker("", selection: $visibility) {
                    Text(visibilityTitle("public")).tag("public")
                    Text(visibilityTitle("private")).tag("private")
                }
            }
            Divider()
            menuRow(ATHLTHLocalization.choose(english: "Joining", norwegian: "Innmelding"),
                    value: joinTitle(joinMode)) {
                Picker("", selection: $joinMode) {
                    if visibility == "public" { Text(joinTitle("open")).tag("open") }
                    Text(joinTitle("approval")).tag("approval")
                    Text(joinTitle("invite_only")).tag("invite_only")
                }
            }
            Divider()
            Toggle(isOn: $membersVisible) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(english: "Show members to others", norwegian: "Vis medlemmene for andre"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Text(ATHLTHLocalization.choose(
                        english: "When off, only members see who is in the club. Private profiles are never shown.",
                        norwegian: "Når det er av, ser bare medlemmer hvem som er med. Private profiler vises aldri."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(theme.emerald)
            .padding(.vertical, 12)
            Divider()
            menuRow(ATHLTHLocalization.choose(english: "Who can add content", norwegian: "Hvem kan legge til innhold"),
                    value: creatorsTitle(membersCanCreateContent)) {
                Picker("", selection: $membersCanCreateContent) {
                    Text(creatorsTitle(true)).tag(true)
                    Text(creatorsTitle(false)).tag(false)
                }
            }
            Text(ATHLTHLocalization.choose(
                english: "Covers sessions, challenges and the club library. Admins, coaches and contributors can always add content.",
                norwegian: "Gjelder fellesøkter, utfordringer og klubbiblioteket. Admin, trenere og bidragsytere kan alltid legge til."))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 14)
            if !featuredChallenges.isEmpty || selectedFeaturedChallengeID != nil {
                Divider()
                menuRow(ATHLTHLocalization.choose(english: "Featured challenge", norwegian: "Fremhevet utfordring"),
                        value: featuredChallengeTitle) {
                    Picker("", selection: $selectedFeaturedChallengeID) {
                        Text(ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")).tag(nil as UUID?)
                        ForEach(featuredChallenges) { challenge in
                            Text(challenge.title).tag(challenge.id as UUID?)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .athlthPlanCard(radius: 24)
    }

    private func menuRow<Content: View>(_ title: String, value: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Spacer(minLength: 8)
                Text(value)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func visibilityTitle(_ value: String) -> String {
        value == "private"
            ? ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
            : ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
    }

    private func joinTitle(_ value: String) -> String {
        switch value {
        case "open": ATHLTHLocalization.choose(english: "Anyone can join", norwegian: "Alle kan bli med")
        case "approval": ATHLTHLocalization.choose(english: "Needs approval", norwegian: "Krever godkjenning")
        default: ATHLTHLocalization.choose(english: "Invitation only", norwegian: "Kun invitasjon")
        }
    }

    private func creatorsTitle(_ membersCanCreate: Bool) -> String {
        membersCanCreate
            ? ATHLTHLocalization.choose(english: "All members", norwegian: "Alle medlemmer")
            : ATHLTHLocalization.choose(english: "Admins and coaches", norwegian: "Admin og trenere")
    }

    private var featuredChallenges: [CommunityGroupChallengeRecord] {
        let now = Date()
        return groups.challenges(in: currentGroup.id)
            .filter {
                $0.challengeKind == "weekly" && $0.status != "draft" &&
                $0.status != "cancelled" && $0.endsAt >= now
            }
            .sorted { $0.startsAt < $1.startsAt }
    }

    private var featuredChallengeTitle: String {
        featuredChallenges.first { $0.id == selectedFeaturedChallengeID }?.title
            ?? ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")
    }

    // MARK: - Actions

    private var canSave: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && !saving
    }

    private func show(_ message: String) {
        saveError = message
        showingSaveError = true
    }

    private func prepare(_ item: PhotosPickerItem, for target: CommunityImageCropTarget) async {
        defer {
            selectedPhoto = nil
            selectedHeaderPhoto = nil
        }
        let failure = ATHLTHLocalization.choose(
            english: "ATHLTH could not prepare that picture. Try another photo.",
            norwegian: "ATHLTH klarte ikke å klargjøre bildet. Prøv et annet.")
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let prepared = await CommunityImageProcessor.prepareJPEG(data, maxPixelSize: 2_400, quality: 0.92),
                  let image = UIImage(data: prepared) else {
                show(failure)
                return
            }
            cropRequest = CommunityImageCropRequest(image: image, target: target)
        } catch {
            show(error.localizedDescription)
        }
    }

    private func removeCover() async {
        saving = true
        defer { saving = false }
        if await groups.removeGroupHeaderImage(currentGroup) {
            selectedHeaderArtwork = nil
            selectedHeaderImageData = nil
        } else {
            show(groups.errorMessage ?? ATHLTHLocalization.choose(
                english: "ATHLTH could not remove the picture.", norwegian: "ATHLTH klarte ikke å fjerne bildet."))
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }

        var saved = await groups.updateGroup(
            currentGroup,
            name: name,
            locationName: locationName,
            summary: summary,
            visibility: visibility,
            joinMode: joinMode,
            membersCanCreateContent: membersCanCreateContent,
            themeKey: theme.rawValue,
            membersVisible: membersVisible
        )
        if saved, let selectedImageData {
            saved = await groups.uploadGroupImage(currentGroup, jpegData: selectedImageData)
        }
        if saved, let selectedHeaderImageData {
            saved = await groups.uploadGroupHeaderImage(currentGroup, jpegData: selectedHeaderImageData)
        } else if saved, let selectedHeaderArtwork,
                  currentGroup.headerImageURL != selectedHeaderArtwork.reference {
            saved = await groups.setGroupHeaderArtwork(currentGroup, artwork: selectedHeaderArtwork)
        }
        if saved, selectedFeaturedChallengeID != currentGroup.featuredChallengeID {
            saved = await groups.setFeaturedChallenge(selectedFeaturedChallengeID, in: currentGroup)
        }

        if saved {
            dismiss()
        } else {
            show(groups.errorMessage ?? ATHLTHLocalization.choose(
                english: "ATHLTH could not save the club changes.",
                norwegian: "ATHLTH klarte ikke å lagre klubbendringene."))
        }
    }
}

/// The names shown for the built-in cover pictures in club settings.
enum CommunityClubArtworkNames {
    static let order: [ATHLTHStandardArtwork] = [
        .sprint, .walking, .mountain, .progress, .running, .endurance,
        .adventure, .recovery, .relax, .strength, .consistency, .event
    ]

    static func title(for artwork: ATHLTHStandardArtwork) -> String {
        switch artwork {
        case .sprint: "Sprint"
        case .walking: ATHLTHLocalization.choose(english: "Hike", norwegian: "Tur")
        case .mountain: ATHLTHLocalization.choose(english: "Mountain", norwegian: "Fjell")
        case .progress: ATHLTHLocalization.choose(english: "Stairs", norwegian: "Trapper")
        case .running: ATHLTHLocalization.choose(english: "Track", norwegian: "Bane")
        case .endurance: ATHLTHLocalization.choose(english: "Park run", norwegian: "Parkløp")
        case .adventure: ATHLTHLocalization.choose(english: "Beach", norwegian: "Strand")
        case .recovery: "Yoga"
        case .relax: ATHLTHLocalization.choose(english: "Calm", norwegian: "Ro")
        case .strength: ATHLTHLocalization.choose(english: "Shoes", norwegian: "Sko")
        case .consistency: ATHLTHLocalization.choose(english: "Log", norwegian: "Logg")
        case .event: ATHLTHLocalization.choose(english: "Pool", norwegian: "Basseng")
        }
    }
}
