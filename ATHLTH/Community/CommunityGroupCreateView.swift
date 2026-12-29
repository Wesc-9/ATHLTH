import SwiftUI
import PhotosUI
import UIKit

/// UI-only draft. The existing store remains the owner of inserts, roles and uploads.
struct CommunityClubCreationDraft {
    var name = ""
    var summary = ""
    var location = ""
    private(set) var visibility = "public"
    private(set) var joinMode = "open"
    var membersCanCreateContent = true

    init() {}

    static let maxName = 80
    static let maxLocation = 120
    static let maxSummary = 800

    var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanLocation: String { location.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canCreate: Bool { cleanName.count >= 2 && cleanName.count <= Self.maxName }

    var availableJoinModes: [String] {
        visibility == "private" ? ["approval", "invite_only"] : ["open", "approval", "invite_only"]
    }

    mutating func setVisibility(_ value: String) {
        guard ["public", "private"].contains(value) else { return }
        visibility = value
        if !availableJoinModes.contains(joinMode) { joinMode = "invite_only" }
    }

    mutating func setJoinMode(_ value: String) {
        guard availableJoinModes.contains(value) else { return }
        joinMode = value
    }
}

struct CommunityGroupCreateView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var draft = CommunityClubCreationDraft()
    @State private var profilePhoto: PhotosPickerItem?
    @State private var headerPhoto: PhotosPickerItem?
    @State private var avatar: DraftPhoto?
    @State private var cover: DraftPhoto?
    @State private var artwork: ATHLTHStandardArtwork?
    @State private var cropRequest: CommunityImageCropRequest?
    @State private var processingPhoto = false
    @State private var saving = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?
    @ScaledMetric(relativeTo: .title2) private var heroHeight: CGFloat = 205

    private enum Field: Hashable { case name, location, summary }
    private struct DraftPhoto {
        let data: Data
        let image: UIImage
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var mediaBusy: Bool { saving || processingPhoto || cropRequest != nil || profilePhoto != nil || headerPhoto != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heroPreview
                    artworkCard
                    informationCard
                    visibilityCard
                    membershipCard
                    permissionsCard
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .disabled(saving)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPremiumCanvas(accent: ATHLTHPlanDesign.accentInk.opacity(0.16)).ignoresSafeArea())
            .navigationTitle(tr("Create club", "Opprett klubb"))
            .navigationBarTitleDisplayMode(.inline)
            .tint(ATHLTHTheme.primaryAction)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                        .disabled(saving)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .task(id: profilePhoto) {
                guard let item = profilePhoto else { return }
                await prepare(item, target: .clubImage)
            }
            .task(id: headerPhoto) {
                guard let item = headerPhoto else { return }
                await prepare(item, target: .wideCover)
            }
            .fullScreenCover(item: $cropRequest) { request in
                CommunityImageCropEditor(request: request) { data in
                    guard data.count <= 5_242_880, let image = UIImage(data: data) else {
                        errorMessage = tr("Could not prepare image. Try another photo.", "Kunne ikke klargjøre bildet. Prøv et annet bilde.")
                        return
                    }
                    let photo = DraftPhoto(data: data, image: image)
                    if request.target == .clubImage {
                        avatar = photo
                    } else {
                        cover = photo
                        artwork = nil
                    }
                    errorMessage = nil
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private var previewChips: [ATHLTHClubHeroChip] {
        var chips: [ATHLTHClubHeroChip] = [
            .visibility(isPrivate: draft.visibility == "private"),
            .init(title: tr("1 member", "1 medlem"), icon: "person.2.fill")
        ]
        if !draft.cleanLocation.isEmpty { chips.append(.init(title: draft.cleanLocation, icon: "location.fill")) }
        return chips
    }

    private var heroPreview: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { geometry in
                Group {
                    if let cover {
                        Image(uiImage: cover.image).resizable().scaledToFill()
                    } else if let artwork, let image = artwork.resolvedUIImage {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        ATHLTHClubHeroFallback()
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .accessibilityHidden(true)
            }
            ATHLTHClubHeroShade()

            ATHLTHClubHeroIdentity(
                name: draft.cleanName.isEmpty ? tr("Your club", "Din klubb") : draft.cleanName,
                summary: draft.summary,
                chips: previewChips
            ) {
                ATHLTHClubHeroAvatar {
                    if let avatar {
                        Image(uiImage: avatar.image).resizable().scaledToFill()
                    } else {
                        ATHLTHClubHeroAvatarFallback()
                    }
                }
            }.padding(18)

            VStack {
                HStack {
                    Spacer()
                    if processingPhoto {
                        ProgressView().tint(.white).padding(12)
                            .background(Color.black.opacity(0.28), in: Circle())
                    }
                }
                Spacer()
            }.padding(12)
        }
        .frame(height: heroHeight)
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .accessibilityIdentifier("athlth-create-club-preview")
    }

    private var artworkCard: some View {
        let mediaAccentInk = ATHLTHPlanDesign.accentInk
        let mediaSelectedSurface = ATHLTHPlanDesign.selectedSurface
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle(tr("Club images", "Klubbilder"))
            HStack(spacing: 8) {
                PhotosPicker(selection: $headerPhoto, matching: .images) {
                    mediaButton(
                        tr("Header image", "Toppbilde"),
                        icon: "photo",
                        selected: cover != nil || artwork != nil,
                        accentInk: mediaAccentInk,
                        selectedSurface: mediaSelectedSurface
                    )
                }.buttonStyle(.plain)
                PhotosPicker(selection: $profilePhoto, matching: .images) {
                    mediaButton(
                        tr("Profile image", "Profilbilde"),
                        icon: "person.crop.square",
                        selected: avatar != nil,
                        accentInk: mediaAccentInk,
                        selectedSurface: mediaSelectedSurface
                    )
                }.buttonStyle(.plain)
            }
            if cover != nil || artwork != nil || avatar != nil {
                HStack(spacing: 12) {
                    if cover != nil || artwork != nil {
                        Button(tr("Remove header", "Fjern toppbilde")) { cover = nil; artwork = nil }
                    }
                    if avatar != nil { Button(tr("Remove profile image", "Fjern profilbilde")) { avatar = nil } }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            Divider()
            Text(tr("Or choose an ATHLTH image", "Eller velg et ATHLTH-bilde"))
                .font(.subheadline.weight(.medium))
            ATHLTHStandardArtworkPicker(selection: Binding(
                get: { artwork },
                set: { value in
                    artwork = value
                    if value != nil { cover = nil }
                }
            ))
        }
        .padding(14).athlthPlanCard()
        .disabled(mediaBusy)
    }

    private var informationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(tr("Club information", "Klubbinfo"))
            fieldLabel(tr("Club name", "Klubbnavn"))
            TextField(tr("Name of the club", "Navn på klubben"), text: limited(\.name, maxLength: CommunityClubCreationDraft.maxName))
                .focused($focusedField, equals: .name)
                .submitLabel(.next)
                .onSubmit { focusedField = .location }
                .accessibilityLabel(tr("Club name", "Klubbnavn"))
                .accessibilityIdentifier("athlth-create-club-name")
            Divider()
            fieldLabel(tr("Location (optional)", "Sted (valgfritt)"))
            TextField(tr("City or training location", "Sted eller treningsområde"), text: limited(\.location, maxLength: CommunityClubCreationDraft.maxLocation))
                .textContentType(.location)
                .focused($focusedField, equals: .location)
                .submitLabel(.next)
                .onSubmit { focusedField = .summary }
                .accessibilityLabel(tr("Location (optional)", "Sted (valgfritt)"))
            Divider()
            fieldLabel(tr("Description (optional)", "Beskrivelse (valgfritt)"))
            TextField(tr("What is your club about?", "Hva handler klubben om?"), text: limited(\.summary, maxLength: CommunityClubCreationDraft.maxSummary), axis: .vertical)
                .lineLimit(2...5)
                .focused($focusedField, equals: .summary)
                .accessibilityLabel(tr("Description (optional)", "Beskrivelse (valgfritt)"))
        }.font(.body).padding(14).athlthPlanCard()
    }

    private var visibilityCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(tr("Visibility", "Synlighet"))
            option(tr("Public", "Offentlig"), detail: tr("Suggested and found by everyone.", "Foreslås og kan finnes av alle."), symbol: "globe", selected: draft.visibility == "public") {
                draft.setVisibility("public")
            }
            Divider()
            option(tr("Private", "Privat"), detail: tr("Only found by searching. Members and content are hidden.", "Finnes bare ved søk. Medlemmer og innhold er skjult."), symbol: "lock", selected: draft.visibility == "private") {
                draft.setVisibility("private")
            }
        }.padding(14).athlthPlanCard()
    }

    private var membershipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(tr("Membership", "Medlemskap"))
            if draft.visibility == "public" {
                option(tr("Open", "Åpent"), detail: tr("Anyone can join.", "Alle kan melde seg inn."), symbol: "person.badge.plus", selected: draft.joinMode == "open") { draft.setJoinMode("open") }
                Divider()
            }
            option(tr("Approval required", "Krever godkjenning"), detail: tr("An owner or administrator approves requests.", "Eier eller administrator godkjenner forespørsler."), symbol: "person.badge.clock", selected: draft.joinMode == "approval") { draft.setJoinMode("approval") }
            Divider()
            option(tr("Invitation only", "Kun invitasjon"), detail: tr("Only invited people can join.", "Kun inviterte kan bli medlem."), symbol: "envelope", selected: draft.joinMode == "invite_only") { draft.setJoinMode("invite_only") }
        }.padding(14).athlthPlanCard()
    }

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Member permissions", "Medlemstillatelser"))
            Toggle(isOn: $draft.membersCanCreateContent) {
                Label(tr("Everyone can add content", "Alle kan legge til innhold"), systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
            }.tint(ATHLTHTheme.primaryAction)
            Text(draft.membersCanCreateContent
                 ? tr("Members can add sessions, challenges and content in the club library.", "Medlemmer kan legge til fellesøkter, utfordringer og innhold i klubbiblioteket.")
                 : tr("Only owners, admins, coaches and contributors can add content.", "Kun eier, admin, trenere og bidragsytere kan legge til innhold."))
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(14).athlthPlanCard()
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityIdentifier("athlth-create-club-error")
            }
        Button {
            focusedField = nil
            Task { await create() }
        } label: {
            HStack(spacing: 8) {
                if saving { ProgressView().tint(.white) }
                else { Image(systemName: "checkmark.circle.fill") }
                Text(saving ? tr("Creating…", "Oppretter…") : tr("Create club", "Opprett klubb"))
                    .font(.headline)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(ATHLTHTheme.primaryAction.opacity(draft.canCreate && !mediaBusy ? 1 : 0.45), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!draft.canCreate || mediaBusy)
        .accessibilityIdentifier("athlth-create-club-submit")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func limited(_ path: WritableKeyPath<CommunityClubCreationDraft, String>, maxLength: Int) -> Binding<String> {
        Binding(get: { draft[keyPath: path] }, set: { draft[keyPath: path] = String($0.prefix(maxLength)) })
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(.title2, design: .serif).weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink).accessibilityAddTraits(.isHeader)
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.secondaryInk).accessibilityHidden(true)
    }

    nonisolated private func mediaButton(
        _ title: String,
        icon: String,
        selected: Bool,
        accentInk: Color,
        selectedSurface: Color
    ) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
            if selected { Image(systemName: "checkmark.circle.fill").font(.caption) }
        }.font(.subheadline.weight(.medium))
            .foregroundStyle(accentInk)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(selectedSurface, in: RoundedRectangle(cornerRadius: 13))
    }

    private func option(_ title: String, detail: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 38, height: 38)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(selected ? ATHLTHTheme.primaryAction : ATHLTHPlanDesign.secondaryInk)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @MainActor private func prepare(_ item: PhotosPickerItem, target: CommunityImageCropTarget) async {
        guard !saving, !processingPhoto else {
            if target == .clubImage { profilePhoto = nil } else { headerPhoto = nil }
            return
        }
        processingPhoto = true
        errorMessage = nil
        defer {
            processingPhoto = false
            if target == .clubImage { profilePhoto = nil } else { headerPhoto = nil }
        }
        do {
            guard let source = try await item.loadTransferable(type: Data.self),
                  let data = await CommunityImageProcessor.prepareJPEG(source, maxPixelSize: 2400, quality: 0.92),
                  let image = UIImage(data: data) else {
                if !Task.isCancelled { errorMessage = tr("Could not prepare image. Try another photo.", "Kunne ikke klargjøre bildet. Prøv et annet bilde.") }
                return
            }
            guard !Task.isCancelled else { return }
            cropRequest = CommunityImageCropRequest(image: image, target: target)
        } catch {
            if !Task.isCancelled { errorMessage = tr("Could not prepare image. Try another photo.", "Kunne ikke klargjøre bildet. Prøv et annet bilde.") }
        }
    }

    @MainActor private func create() async {
        guard draft.canCreate, !mediaBusy else { return }
        saving = true
        errorMessage = nil
        groups.errorMessage = nil
        let ok = await groups.createGroup(name: draft.cleanName, summary: draft.summary, locationName: draft.cleanLocation,
            visibility: draft.visibility, joinMode: draft.joinMode, membersCanCreateContent: draft.membersCanCreateContent,
            imageJPEGData: avatar?.data, headerImageJPEGData: cover?.data, headerArtworkReference: artwork?.reference)
        saving = false
        if ok {
            dismiss()
        } else {
            errorMessage = groups.errorMessage ?? tr("Could not create club. Try again.", "Kunne ikke opprette klubben. Prøv igjen.")
        }
    }
}
