import PhotosUI
import SwiftUI
import UIKit

struct ATHLTHEditProfileView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: SupabaseAccountService
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var trophyStore: TrophyStore

    // Allows the same header picker and upload/cropping flow to be
    // reused from the profile hero instead of creating a second editor.
    var onEditHeader: (() -> Void)? = nil
    var previewStats: ProfilePerformanceStats? = nil
    var onProfileLayoutChanged: ((ATHLTHProfileLayout) -> Void)? = nil

    @State private var displayName = ""
    @State private var username = ""
    @State private var bio = ""
    @State private var selectedTrainingFocuses: Set<ProfileTrainingFocus> = []
    @State private var trainingFocusExpanded = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedAvatarData: Data?
    @State private var selectedAvatarPreview: UIImage?
    @State private var pendingAvatarCropImage: UIImage?
    @State private var showingAvatarCrop = false
    @State private var usernameAvailable: Bool?
    @State private var checkingUsername = false
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var showingRemoveAvatarConfirmation = false
    @State private var showingRemoveHeaderConfirmation = false
    @State private var removingHeader = false
    @State private var editingPublicField: PublicProfileField?
    @State private var loadedProfile = false

    private enum PublicProfileField: String, Identifiable {
        case name, username, bio

        var id: String { rawValue }

        var title: String {
            switch self {
            case .name:
                return ATHLTHLocalization.choose(english: "Display name", norwegian: "Visningsnavn")
            case .username:
                return ATHLTHLocalization.choose(english: "Username", norwegian: "Brukernavn")
            case .bio:
                return "Bio"
            }
        }
    }

    @AppStorage("hasEditedATHLTHProfile")
    private var hasEditedATHLTHProfile = false

    var body: some View {
        ZStack {
            ATHLTHTrainDesign.canvas.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 18) {
                    profileIdentityCard

                    NavigationLink {
                        ATHLTHProfileAudiencePreview(
                            name: session.profile.displayName,
                            username: session.profile.username,
                            bio: session.profile.bio,
                            privacy: social.privacy?.userID == session.profile.userID ? social.privacy : nil,
                            stats: previewStats,
                            gear: gear.items.filter { $0.userID == session.profile.userID },
                            trophies: trophyStore.showcaseTrophies.filter { !$0.isPrivateGoalAward }
                        )
                    } label: {
                        ATHLTHCard {
                            HStack(spacing: 12) {
                                Image(systemName: "eye").foregroundStyle(ATHLTHTheme.accentDeep)
                                Text(ATHLTHLocalization.choose(english: "View profile as", norwegian: "Se som"))
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    .buttonStyle(.plain)

                    VStack(spacing: 12) {
                        ATHLTHSectionHeader(title: ATHLTHLocalization.choose(
                            english: "Public profile",
                            norwegian: "Offentlig profil"
                        ))
                            .padding(.horizontal, 2)

                        publicProfileCard
                    }

                    VStack(spacing: 12) {
                        ATHLTHSectionHeader(title: ATHLTHLocalization.choose(english: "Training identity", norwegian: "Treningsprofil"))
                            .padding(.horizontal, 2)

                        trainingIdentityCard
                        NavigationLink {
                            ATHLTHPTApplicationView()
                        } label: {
                            ATHLTHCard {
                                HStack(spacing: 13) {
                                    Image(systemName: "person.badge.shield.checkmark").foregroundStyle(ATHLTHTheme.accentDeep)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Personlig trener").font(.subheadline.weight(.semibold))
                                        Text("Søk om PT-status eller se søknaden din").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }


                    VStack(spacing: 12) {
                        ATHLTHSectionHeader(
                            title:
                                ATHLTHLocalization.choose(
                                    english: "My gear",
                                    norwegian: "Mitt utstyr"
                                )
                        )
                            .padding(.horizontal, 2)

                        gearCard
                    }

                    NavigationLink {
                        ATHLTHPrivacyCenterView(onProfileLayoutChanged: onProfileLayoutChanged)
                    } label: {
                        ATHLTHCard {
                            HStack(spacing: 13) {
                                Image(systemName: "person.crop.circle.badge.checkmark")
                                    .font(.headline)
                                    .foregroundStyle(ATHLTHTheme.accentDeep)
                                    .frame(width: 43, height: 43)
                                    .background(ATHLTHTheme.accentSoft,
                                                in: RoundedRectangle(cornerRadius: 13))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Visibility & social permissions",
                                        norwegian: "Synlighet og sosiale tillatelser"
                                    ))
                                    .font(.subheadline.weight(.semibold))
                                    Text(ATHLTHLocalization.choose(
                                        english: "Profile, friend requests, messages, challenges and sharing",
                                        norwegian: "Profil, venneforespørsler, meldinger, utfordringer og deling"
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 6)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-profile-social-privacy")

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 30, height: 30)
                            .background(
                                ATHLTHTheme.accentSoft,
                                in: RoundedRectangle(
                                    cornerRadius: 10,
                                    style: .continuous
                                )
                            )

                        Text(
                            "Display name, username, bio and profile photo are social profile data. Health details remain private and are managed separately."
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 12)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 120)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(
            ATHLTHLocalization.choose(
                english: "Edit profile",
                norwegian: "Rediger profil"
            )
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await saveProfile() }
                } label: {
                    Group {
                        if saving {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                                .frame(width: 48)
                        } else {
                            Text(ATHLTHLocalization.choose(
                                english: "Save", norwegian: "Lagre"
                            ))
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 48)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 8)
                    .background(
                        canSave && !saving
                            ? ATHLTHTheme.accentDeep
                            : ATHLTHTheme.mutedText.opacity(0.45),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSave || saving)
                .accessibilityLabel(
                    saving ? ATHLTHLocalization.choose(english: "Saving profile", norwegian: "Lagrer profil") : ATHLTHLocalization.choose(english: "Save profile", norwegian: "Lagre profil")
                )
            }
        }
        .onAppear(perform: loadCurrentProfile)
        .sheet(item: $editingPublicField) { field in
            publicFieldEditor(for: field)
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Remove profile picture?",
                norwegian: "Fjerne profilbildet?"
            ),
            isPresented: $showingRemoveAvatarConfirmation,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Remove picture", norwegian: "Fjern bilde"
            ), role: .destructive) {
                Task { await removePhoto() }
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "The profile will show a default avatar.",
                norwegian: "Profilen viser standardikonet når bildet fjernes."
            ))
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Remove profile header?",
                norwegian: "Fjerne headerbildet?"
            ),
            isPresented: $showingRemoveHeaderConfirmation,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Remove header picture", norwegian: "Fjern headerbilde"
            ), role: .destructive) {
                Task { await resetHeaderPicture() }
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Your profile header will return to ATHLTH's default image.",
                norwegian: "Profilheaderen går tilbake til standardbildet fra ATHLTH."
            ))
        }
        .task {
            await gear.refresh()
        }
        .onChange(of: selectedPhoto) { _, newItem in
            guard let newItem else { return }
            Task {
                do {
                    guard
                        let data = try await newItem.loadTransferable(
                            type: Data.self
                        ),
                        let image = UIImage(data: data),
                        let preparedImage =
                            ATHLTHAvatarCropper.prepare(image)
                    else {
                        throw ProfileEditingError.invalidImage
                    }

                    await MainActor.run {
                        pendingAvatarCropImage = preparedImage
                        showingAvatarCrop = true
                        errorMessage = nil
                    }
                } catch {
                    await MainActor.run {
                        selectedPhoto = nil
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
        .fullScreenCover(
            isPresented: $showingAvatarCrop
        ) {
            if let pendingAvatarCropImage {
                ATHLTHAvatarCropView(
                    image: pendingAvatarCropImage,
                    onCancel: {
                        selectedPhoto = nil
                        self.pendingAvatarCropImage = nil
                        showingAvatarCrop = false
                    },
                    onUse: { jpegData in
                        selectedAvatarData = jpegData
                        selectedAvatarPreview = UIImage(data: jpegData)
                        selectedPhoto = nil
                        self.pendingAvatarCropImage = nil
                        showingAvatarCrop = false
                    }
                )
            }
        }
        .task(id: username) {
            await checkUsername()
        }
        .alert(
            "ATHLTH",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: {
                    if !$0 {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var profileIdentityCard: some View {
        ATHLTHCard {
            VStack(spacing: 10) {
                ZStack(alignment: .bottom) {
                    headerPicturePreview
                        .overlay(alignment: .topTrailing) {
                            if hasCustomHeader {
                                removePictureButton(
                                    label: ATHLTHLocalization.choose(
                                        english: "Remove header picture",
                                        norwegian: "Fjern headerbilde"
                                    ),
                                    disabled: saving || removingHeader
                                ) {
                                    showingRemoveHeaderConfirmation = true
                                }
                                .padding(9)
                            }
                        }

                    avatarPreview
                        .overlay(alignment: .topTrailing) {
                            if session.profile.avatarURL != nil ||
                                selectedAvatarData != nil {
                                removePictureButton(
                                    label: ATHLTHLocalization.choose(
                                        english: "Remove profile picture",
                                        norwegian: "Fjern profilbilde"
                                    ),
                                    disabled: saving
                                ) {
                                    showingRemoveAvatarConfirmation = true
                                }
                                .offset(x: 5, y: -2)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            PhotosPicker(
                                selection: $selectedPhoto,
                                matching: .images
                            ) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(ATHLTHTheme.accentDeep, in: Circle())
                                    .overlay {
                                        Circle().stroke(.white, lineWidth: 2)
                                    }
                            }
                            .buttonStyle(.plain)
                            .disabled(saving)
                            .accessibilityLabel(ATHLTHLocalization.choose(
                                english: "Change profile picture",
                                norwegian: "Bytt profilbilde"
                            ))
                            .offset(x: 2, y: 2)
                        }
                        .offset(y: 58)
                }
                .padding(.bottom, 58)

                VStack(spacing: 5) {
                    Text(displayName.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty
                        ? ATHLTHLocalization.choose(
                            english: "Your profile", norwegian: "Din profil"
                        )
                        : displayName)
                        .font(.system(size: 28, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    if !cleanedUsername.isEmpty {
                        Text("@\(cleanedUsername)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .lineLimit(1)
                    }

                    Label(
                        visibilityLabel,
                        systemImage: "globe"
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(ATHLTHTheme.champagneSoft, in: Capsule())
                    .padding(.top, 3)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 9)

                Rectangle()
                    .fill(ATHLTHTheme.divider)
                    .frame(height: 0.7)

                HStack(spacing: 10) {
                    PhotosPicker(
                        selection: $selectedPhoto,
                        matching: .images
                    ) {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Change picture",
                                norwegian: "Bytt bilde"
                            ),
                            systemImage: "photo.on.rectangle"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(
                            ATHLTHTheme.accentSoft,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)

                    if let onEditHeader {
                        Button(action: onEditHeader) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Change header picture",
                                    norwegian: "Endre headerbilde"
                                ),
                                systemImage: "photo.on.rectangle.angled"
                            )
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                ATHLTHTheme.champagneSoft,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(removingHeader || saving)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var hasCustomHeader: Bool {
        session.profile.headerImageURL != nil ||
            (session.profile.headerArtworkName != nil &&
             session.profile.headerArtworkName != "ProfileHero")
    }

    private var visibilityLabel: String {
        switch social.privacy?.profileVisibility {
        case "private":
            return ATHLTHLocalization.choose(
                english: "Private profile", norwegian: "Privat profil"
            )
        case "friends":
            return ATHLTHLocalization.choose(
                english: "Followers", norwegian: "Følgere"
            )
        case "public":
            return ATHLTHLocalization.choose(
                english: "Public identity", norwegian: "Offentlig identitet"
            )
        default:
            return ATHLTHLocalization.choose(
                english: "Visibility not loaded", norwegian: "Synlighet ikke lastet"
            )
        }
    }

    private var headerPicturePreview: some View {
        GeometryReader { viewport in
            Group {
                if let url = session.profile.headerImageURL {
                    ATHLTHStorageImage(url: url, maxPixelSize: 640) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Image(session.profile.headerArtworkName ?? "ProfileHero")
                                .resizable().scaledToFill()
                        }
                    }
                } else {
                    Image(session.profile.headerArtworkName ?? "ProfileHero")
                        .resizable().scaledToFill()
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .clipped()
        }
        .frame(height: 158)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityHidden(true)
    }

    private func removePictureButton(
        label: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(ATHLTHTheme.accentDeep.opacity(0.88), in: Circle())
                .overlay {
                    Circle().stroke(.white.opacity(0.96), lineWidth: 1.5)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    private var publicProfileCard: some View {
        ATHLTHCard {
            VStack(spacing: 0) {
                publicProfileRow(
                    title: ATHLTHLocalization.choose(
                        english: "Display name", norwegian: "Visningsnavn"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Shown on your ATHLTH profile.",
                        norwegian: "Vises på profilen din."
                    ),
                    value: displayName,
                    icon: "person.fill"
                ) {
                    editingPublicField = .name
                }

                profileDivider

                publicProfileRow(
                    title: ATHLTHLocalization.choose(
                        english: "Username", norwegian: "Brukernavn"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Your unique ATHLTH identity.",
                        norwegian: "Din unike identitet på ATHLTH."
                    ),
                    value: "@\(cleanedUsername)",
                    icon: "at"
                ) {
                    editingPublicField = .username
                }

                profileDivider

                publicProfileRow(
                    title: "Bio",
                    subtitle: ATHLTHLocalization.choose(
                        english: "Tell people a little about yourself.",
                        norwegian: "Fortell litt om deg selv."
                    ),
                    value: bio.isEmpty
                        ? ATHLTHLocalization.choose(
                            english: "Add bio", norwegian: "Legg til bio"
                        )
                        : bio,
                    icon: "text.alignleft"
                ) {
                    editingPublicField = .bio
                }

            }
        }
    }

    private func publicProfileRow(
        title: String,
        subtitle: String,
        value: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            publicProfileRowContent(
                title: title, subtitle: subtitle, value: value, icon: icon
            )
        }
        .buttonStyle(.plain)
    }

    private func publicProfileRowContent(
        title: String,
        subtitle: String,
        value: String,
        icon: String
    ) -> some View {
        HStack(spacing: 11) {
            profileFieldIcon(icon)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            Spacer(minLength: 6)

            Text(value)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 116, alignment: .trailing)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(minHeight: 72)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func publicFieldEditor(
        for field: PublicProfileField
    ) -> some View {
        NavigationStack {
            Form {
                Section {
                    switch field {
                    case .name:
                        TextField(
                            ATHLTHLocalization.choose(
                                english: "Display name", norwegian: "Visningsnavn"
                            ),
                            text: $displayName
                        )
                        .textContentType(.name)
                    case .username:
                        TextField(
                            ATHLTHLocalization.choose(
                                english: "Username", norwegian: "Brukernavn"
                            ),
                            text: $username
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)

                        usernameStatus
                    case .bio:
                        TextField(
                            ATHLTHLocalization.choose(
                                english: "Tell people about yourself",
                                norwegian: "Fortell litt om deg selv"
                            ),
                            text: $bio,
                            axis: .vertical
                        )
                        .lineLimit(3...7)
                        Text("\(bio.count)/160")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(
                                bio.count > 160 ? Color.red : ATHLTHTheme.mutedText
                            )
                    }
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "Your changes will be saved when you tap Save on the profile screen.",
                        norwegian: "Endringene lagres når du trykker Lagre på profilsiden."
                    ))
                }
            }
            .athlthBrandedForm()
            .navigationTitle(field.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) {
                        editingPublicField = nil
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }


    private var trainingIdentityCard: some View {
        ATHLTHCard {
            VStack(alignment: .leading, spacing: 13) {
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        trainingFocusExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        profileFieldIcon("bolt.heart.fill")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Training focus",
                                norwegian: "Treningsfokus"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            Text(selectedTrainingFocuses.isEmpty
                                ? ATHLTHLocalization.choose(
                                    english: "Choose how you train",
                                    norwegian: "Velg hvordan du trener"
                                )
                                : ATHLTHLocalization.choose(
                                    english: "\(selectedTrainingFocuses.count) selected · Tap to edit",
                                    norwegian: "\(selectedTrainingFocuses.count) valgt · Trykk for å endre"
                                ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer(minLength: 6)
                        Image(systemName: trainingFocusExpanded ? "chevron.up" : "chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Expand or collapse training focus choices",
                    norwegian: "Vis eller skjul valg for treningsfokus"
                ))

                if !selectedTrainingFocuses.isEmpty {
                    // Compact when collapsed, while retaining all selected labels.
                    ViewThatFits(in: .vertical) {
                        trainingFocusChips
                    }
                }

                if trainingFocusExpanded {
                    profileDivider
                    Text(ATHLTHLocalization.choose(
                        english: "Select as many as you like",
                        norwegian: "Velg så mange du ønsker"
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)],
                        spacing: 9
                    ) {
                        ForEach(ProfileTrainingFocus.allCases) { focus in
                            trainingFocusChoice(focus)
                        }
                    }
                }
            }
        }
    }

    private var trainingFocusChips: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 112), spacing: 7)],
            alignment: .leading,
            spacing: 7
        ) {
            ForEach(ProfileTrainingFocus.allCases.filter {
                selectedTrainingFocuses.contains($0)
            }) { focus in
                Label(focus.title, systemImage: focus.systemImage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHTheme.accentSoft, in: Capsule())
            }
        }
    }

    private func trainingFocusChoice(_ focus: ProfileTrainingFocus) -> some View {
        let selected = selectedTrainingFocuses.contains(focus)
        return Button {
            if selected {
                selectedTrainingFocuses.remove(focus)
            } else {
                selectedTrainingFocuses.insert(focus)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: focus.systemImage)
                        .font(.system(size: 18, weight: .medium))
                    Spacer(minLength: 2)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                }
                Text(focus.title)
                    .font(.system(size: 12, weight: .semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(selected ? ATHLTHTheme.accentDeep : ATHLTHTheme.primaryText)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 83, alignment: .topLeading)
            .background(
                selected ? ATHLTHTheme.accentSoft : Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(
                        selected ? ATHLTHTheme.accentDeep.opacity(0.25) : Color.primary.opacity(0.07),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var gearCard: some View {
        NavigationLink {
            ProfileGearManagerView()
        } label: {
            ATHLTHCard {
                HStack(spacing: 13) {
                    Image(systemName: "backpack.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.vitality)
                        .frame(width: 42, height: 42)
                        .background(
                            ATHLTHTheme.vitalitySoft,
                            in: RoundedRectangle(
                                cornerRadius: 13,
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Manage gear",
                                norwegian: "Administrer utstyr"
                            )
                        )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)

                        Text(
                            gear.items.isEmpty
                                ? ATHLTHLocalization.choose(
                                    english: "Add watches, shoes, headphones and more.",
                                    norwegian: "Legg til klokker, sko, hodetelefoner og mer."
                                )
                                : ATHLTHLocalization.counted(
                                    gear.items.count,
                                    englishSingular: "saved item",
                                    englishPlural: "saved items",
                                    norwegianSingular: "lagret element",
                                    norwegianPlural: "lagrede elementer"
                                )
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
        }
        .buttonStyle(.plain)
    }


    private func profileFieldIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ATHLTHTheme.accentDeep)
            .frame(width: 30, height: 30)
            .background(
                ATHLTHTheme.accentSoft,
                in: RoundedRectangle(
                    cornerRadius: 10,
                    style: .continuous
                )
            )
    }

    private var profileDivider: some View {
        Rectangle()
            .fill(ATHLTHTheme.divider)
            .frame(height: 1)
            .padding(.leading, 42)
    }

    @ViewBuilder
    private var avatarPreview: some View {
        if let image = selectedAvatarPreview {
            SwiftUI.Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 118, height: 118)
                .clipShape(Circle())
                .overlay {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white,
                                    ATHLTHTheme.champagne,
                                    ATHLTHTheme.accent.opacity(0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 3
                        )
                }
                
        } else if let avatarURL = session.profile.avatarURL {
            ATHLTHStorageImage(
                url: avatarURL,
                maxPixelSize: 360
            ) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    avatarFallback
                }
            }
            .frame(width: 118, height: 118)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white,
                                ATHLTHTheme.champagne,
                                ATHLTHTheme.accent.opacity(0.24)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 3
                    )
            }
            
        } else {
            avatarFallback
                .frame(width: 118, height: 118)
                .overlay {
                    Circle()
                        .stroke(
                            Color.white.opacity(0.88),
                            lineWidth: 3
                        )
                }
                
        }
    }

    private var avatarFallback: some View {
        Circle()
            .fill(ATHLTHTheme.accentSoft)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(ATHLTHTheme.accent)
            }
    }

    @ViewBuilder
    private var usernameStatus: some View {
        let clean = cleanedUsername

        if clean == session.profile.username.lowercased() {
            Label("Current username", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if clean.count < 3 {
            Text("Use at least 3 characters.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if checkingUsername {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("Checking availability…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if usernameAvailable == true {
            Label("Username available", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.accent)
        } else if usernameAvailable == false {
            Label("Username unavailable or invalid", systemImage: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private var cleanedUsername: String {
        username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private var canSave: Bool {
        let cleanName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentUsername = session.profile.username.lowercased()
        let usernameOK =
            cleanedUsername == currentUsername ||
            usernameAvailable == true

        return !cleanName.isEmpty &&
            cleanedUsername.count >= 3 &&
            bio.count <= 160 &&
            usernameOK
    }

    private func loadCurrentProfile() {
        guard !loadedProfile else { return }
        loadedProfile = true
        displayName = session.profile.displayName
        username = session.profile.username
        bio = session.profile.bio
        selectedTrainingFocuses = ProfileTrainingFocus.selections(
            ids: session.onboardingProfile?.trainingFocusIDs,
            fallback: session.onboardingProfile?.trainingFocus
        )
        trainingFocusExpanded = selectedTrainingFocuses.isEmpty
        usernameAvailable = nil
    }

    private func checkUsername() async {
        let clean = cleanedUsername

        guard clean != session.profile.username.lowercased(),
              clean.count >= 3
        else {
            usernameAvailable = nil
            checkingUsername = false
            return
        }

        checkingUsername = true
        usernameAvailable = nil

        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }

        do {
            let available = try await accountService.isUsernameAvailable(clean)
            guard !Task.isCancelled else { return }
            usernameAvailable = available
        } catch {
            guard !Task.isCancelled else { return }
            usernameAvailable = false
        }

        checkingUsername = false
    }

    private func removePhoto() async {
        // A removal from the photo's X always removes the displayed avatar.
        // Discard any pending replacement as well, so Save cannot restore it.
        selectedAvatarData = nil
        selectedAvatarPreview = nil
        selectedPhoto = nil
        guard session.profile.avatarURL != nil else { return }

        saving = true
        errorMessage = nil
        defer { saving = false }

        do {
            let bootstrap = try await accountService.removeProfileAvatar()
            session.applyBackendBootstrap(bootstrap)
            await social.refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resetHeaderPicture() async {
        guard !saving && !removingHeader && hasCustomHeader else { return }
        removingHeader = true
        errorMessage = nil
        defer { removingHeader = false }

        do {
            // A missing image uses the built-in default header rather than
            // leaving an invalid remote image reference behind.
            let bootstrap = try await accountService.updateProfileHeader(
                artworkName: "ProfileHero",
                imageURL: nil
            )
            session.applyBackendBootstrap(bootstrap)
            await social.refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveProfile() async {
        guard canSave else { return }

        saving = true
        errorMessage = nil
        defer { saving = false }

        do {
            var avatarURL = session.profile.avatarURL

            if let selectedAvatarData {
                avatarURL = try await accountService.uploadProfileAvatar(
                    jpegData: selectedAvatarData
                )
            }

            let bootstrap = try await accountService.updateProfile(
                displayName: displayName,
                username: cleanedUsername,
                bio: bio,
                avatarURL: avatarURL
            )

            session.applyBackendBootstrap(bootstrap)

            await social.syncOwnProfileTrainingFocuses(
                selectedTrainingFocuses
            )
            if let message = social.errorMessage, !message.isEmpty {
                errorMessage = message
                return
            }
            session.setProfileTrainingFocuses(selectedTrainingFocuses)

            selectedAvatarData = nil
            selectedAvatarPreview = nil
            hasEditedATHLTHProfile = true
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct ATHLTHAvatarCropView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onUse: (Data) -> Void

    @State private var committedScale: CGFloat = 1
    @State private var committedOffset: CGSize = .zero
    @State private var cropSide: CGFloat = 1
    @State private var exportFailed = false
    @GestureState private var gestureScale: CGFloat = 1
    @GestureState private var gestureTranslation: CGSize = .zero

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black
                    .ignoresSafeArea()

                VStack(spacing: 24) {
                    Spacer(minLength: 20)

                    GeometryReader { proxy in
                        let side = max(
                            1,
                            min(
                                proxy.size.width - 32,
                                proxy.size.height,
                                430
                            )
                        )

                        cropCanvas(side: side)
                            .frame(
                                width: side,
                                height: side
                            )
                            .position(
                                x: proxy.size.width / 2,
                                y: proxy.size.height / 2
                            )
                            .onAppear {
                                cropSide = side
                                committedOffset =
                                    clampedOffset(
                                        committedOffset,
                                        scale:
                                            committedScale,
                                        cropSide: side
                                    )
                            }
                            .onChange(
                                of: proxy.size
                            ) { _, _ in
                                cropSide = side
                                committedOffset =
                                    clampedOffset(
                                        committedOffset,
                                        scale:
                                            committedScale,
                                        cropSide: side
                                    )
                            }
                    }
                    .frame(maxHeight: 500)

                    VStack(spacing: 8) {
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Move and scale the photo",
                                norwegian:
                                    "Flytt og skaler bildet"
                            )
                        )
                        .font(.headline)
                        .foregroundStyle(.white)

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Drag to position. Pinch to zoom. The circle shows exactly how your profile photo will appear.",
                                norwegian:
                                    "Dra for å plassere bildet. Knip for å zoome. Sirkelen viser nøyaktig hvordan profilbildet vil se ut."
                            )
                        )
                        .font(.subheadline)
                        .foregroundStyle(
                            .white.opacity(0.68)
                        )
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 26)
                    }

                    Button {
                        committedScale = 1
                        committedOffset = .zero
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Reset crop",
                                norwegian:
                                    "Tilbakestill utsnitt"
                            ),
                            systemImage:
                                "arrow.counterclockwise"
                        )
                        .font(
                            .subheadline.weight(
                                .semibold
                            )
                        )
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 42)
                        .background(
                            .white.opacity(0.12),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 18)
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Crop profile photo",
                    norwegian: "Velg utsnitt"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(
                Color.black,
                for: .navigationBar
            )
            .toolbarColorScheme(
                .dark,
                for: .navigationBar
            )
            .toolbar {
                ToolbarItem(
                    placement: .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        onCancel()
                    }
                }

                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Continue",
                            norwegian: "Fortsett"
                        )
                    ) {
                        useCurrentCrop()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert(
                ATHLTHLocalization.choose(
                    english:
                        "Could not crop photo",
                    norwegian:
                        "Kunne ikke beskjære bildet"
                ),
                isPresented: $exportFailed
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Try a different crop or choose another photo.",
                        norwegian:
                            "Prøv et annet utsnitt eller velg et annet bilde."
                    )
                )
            }
        }
    }

    private func cropCanvas(
        side: CGFloat
    ) -> some View {
        let liveScale =
            ATHLTHAvatarCropper.clampedScale(
                committedScale *
                    gestureScale
            )
        let proposedOffset = CGSize(
            width:
                committedOffset.width +
                gestureTranslation.width,
            height:
                committedOffset.height +
                gestureTranslation.height
        )
        let liveOffset =
            clampedOffset(
                proposedOffset,
                scale: liveScale,
                cropSide: side
            )
        let baseSize =
            ATHLTHAvatarCropper.baseDisplaySize(
                image: image,
                cropSide: side
            )

        return ZStack {
            Color.black.opacity(0.92)

            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(
                    width: baseSize.width,
                    height: baseSize.height
                )
                .scaleEffect(liveScale)
                .offset(liveOffset)
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .overlay {
            Circle()
                .stroke(
                    Color.white.opacity(0.96),
                    lineWidth: 2
                )
        }
        .overlay {
            Circle()
                .stroke(
                    Color.white.opacity(0.22),
                    lineWidth: 8
                )
                .padding(4)
        }
        .contentShape(Circle())
        .simultaneousGesture(
            DragGesture(
                minimumDistance: 0
            )
            .updating(
                $gestureTranslation
            ) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                let proposed = CGSize(
                    width:
                        committedOffset.width +
                        value.translation.width,
                    height:
                        committedOffset.height +
                        value.translation.height
                )

                committedOffset =
                    clampedOffset(
                        proposed,
                        scale:
                            committedScale,
                        cropSide: side
                    )
            }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .updating(
                    $gestureScale
                ) { value, state, _ in
                    state = value
                }
                .onEnded { value in
                    committedScale =
                        ATHLTHAvatarCropper
                            .clampedScale(
                                committedScale *
                                    value
                            )
                    committedOffset =
                        clampedOffset(
                            committedOffset,
                            scale:
                                committedScale,
                            cropSide: side
                        )
                }
        )
        .accessibilityLabel(
            ATHLTHLocalization.choose(
                english:
                    "Profile photo crop",
                norwegian:
                    "Utsnitt for profilbilde"
            )
        )
    }

    private func clampedOffset(
        _ value: CGSize,
        scale: CGFloat,
        cropSide: CGFloat
    ) -> CGSize {
        ATHLTHAvatarCropper.clampedOffset(
            value,
            image: image,
            scale: scale,
            cropSide: cropSide
        )
    }

    private func useCurrentCrop() {
        guard cropSide > 1,
              let data =
                ATHLTHAvatarCropper.jpegData(
                    from: image,
                    cropSide: cropSide,
                    scale:
                        ATHLTHAvatarCropper
                            .clampedScale(
                                committedScale
                            ),
                    offset:
                        clampedOffset(
                            committedOffset,
                            scale:
                                ATHLTHAvatarCropper
                                    .clampedScale(
                                        committedScale
                                    ),
                            cropSide: cropSide
                        )
                )
        else {
            exportFailed = true
            return
        }

        onUse(data)
    }
}

enum ATHLTHAvatarCropper {
    static let maximumZoom: CGFloat = 5
    static let maximumSourceDimension:
        CGFloat = 4_096
    static let outputDimension:
        CGFloat = 1_200

    static func prepare(
        _ image: UIImage
    ) -> UIImage? {
        let sourceWidth =
            image.size.width * image.scale
        let sourceHeight =
            image.size.height * image.scale

        guard sourceWidth > 0,
              sourceHeight > 0
        else {
            return nil
        }

        let longest =
            max(sourceWidth, sourceHeight)
        let reduction =
            min(
                1,
                maximumSourceDimension /
                    longest
            )
        let targetSize = CGSize(
            width:
                max(
                    1,
                    floor(
                        sourceWidth *
                            reduction
                    )
                ),
            height:
                max(
                    1,
                    floor(
                        sourceHeight *
                            reduction
                    )
                )
        )

        let format =
            UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let renderer =
            UIGraphicsImageRenderer(
                size: targetSize,
                format: format
            )

        return renderer.image { _ in
            image.draw(
                in: CGRect(
                    origin: .zero,
                    size: targetSize
                )
            )
        }
    }

    static func clampedScale(
        _ value: CGFloat
    ) -> CGFloat {
        min(
            max(value, 1),
            maximumZoom
        )
    }

    static func baseDisplaySize(
        image: UIImage,
        cropSide: CGFloat
    ) -> CGSize {
        let width = max(image.size.width, 1)
        let height =
            max(image.size.height, 1)
        let aspect = width / height

        if aspect >= 1 {
            return CGSize(
                width: cropSide * aspect,
                height: cropSide
            )
        }

        return CGSize(
            width: cropSide,
            height: cropSide / aspect
        )
    }

    static func clampedOffset(
        _ value: CGSize,
        image: UIImage,
        scale: CGFloat,
        cropSide: CGFloat
    ) -> CGSize {
        let resolvedScale =
            clampedScale(scale)
        let base =
            baseDisplaySize(
                image: image,
                cropSide: cropSide
            )
        let maxX =
            max(
                0,
                (
                    base.width *
                    resolvedScale -
                    cropSide
                ) / 2
            )
        let maxY =
            max(
                0,
                (
                    base.height *
                    resolvedScale -
                    cropSide
                ) / 2
            )

        return CGSize(
            width:
                min(
                    max(value.width, -maxX),
                    maxX
                ),
            height:
                min(
                    max(value.height, -maxY),
                    maxY
                )
        )
    }

    static func jpegData(
        from image: UIImage,
        cropSide: CGFloat,
        scale: CGFloat,
        offset: CGSize
    ) -> Data? {
        guard let source = image.cgImage,
              cropSide > 1
        else {
            return nil
        }

        let sourceWidth =
            CGFloat(source.width)
        let sourceHeight =
            CGFloat(source.height)
        let baseScale =
            max(
                cropSide / sourceWidth,
                cropSide / sourceHeight
            )
        let finalScale =
            baseScale *
            clampedScale(scale)
        let visibleSide =
            min(
                floor(
                    cropSide /
                    finalScale
                ),
                min(
                    sourceWidth,
                    sourceHeight
                )
            )

        guard visibleSide >= 1 else {
            return nil
        }

        let sourceCenterX =
            sourceWidth / 2 -
            offset.width /
            finalScale
        let sourceCenterY =
            sourceHeight / 2 -
            offset.height /
            finalScale
        let maxOriginX =
            max(
                0,
                sourceWidth -
                    visibleSide
            )
        let maxOriginY =
            max(
                0,
                sourceHeight -
                    visibleSide
            )
        let originX =
            min(
                max(
                    floor(
                        sourceCenterX -
                        visibleSide / 2
                    ),
                    0
                ),
                maxOriginX
            )
        let originY =
            min(
                max(
                    floor(
                        sourceCenterY -
                        visibleSide / 2
                    ),
                    0
                ),
                maxOriginY
            )
        let cropRect = CGRect(
            x: originX,
            y: originY,
            width: visibleSide,
            height: visibleSide
        )

        guard let cropped =
                source.cropping(
                    to: cropRect
                )
        else {
            return nil
        }

        let outputSide =
            min(
                outputDimension,
                visibleSide
            )
        let outputSize = CGSize(
            width: outputSide,
            height: outputSide
        )
        let format =
            UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let rendered =
            UIGraphicsImageRenderer(
                size: outputSize,
                format: format
            )
            .image { _ in
                UIImage(
                    cgImage: cropped,
                    scale: 1,
                    orientation: .up
                )
                .draw(
                    in: CGRect(
                        origin: .zero,
                        size: outputSize
                    )
                )
            }

        return rendered.jpegData(
            compressionQuality: 0.86
        )
    }
}

private enum ProfileEditingError: LocalizedError {
    case invalidImage

    var errorDescription: String? {
        ATHLTHLocalization.choose(english: "ATHLTH could not prepare that image. Try another photo.", norwegian: "Bildet kunne ikke klargjøres. Prøv et annet bilde.")
    }
}

private enum HealthProfileField: String, Identifiable {
    case dateOfBirth
    case healthSex
    case weight
    case height
    case maximumHeartRate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dateOfBirth:
            return ATHLTHLocalization.choose(english: "Date of birth", norwegian: "Fødselsdato")
        case .healthSex:
            return ATHLTHLocalization.choose(english: "Sex for health calculations", norwegian: "Kjønn for helseberegninger")
        case .weight:
            return ATHLTHLocalization.choose(english: "Weight", norwegian: "Vekt")
        case .height:
            return ATHLTHLocalization.choose(english: "Height", norwegian: "Høyde")
        case .maximumHeartRate:
            return ATHLTHLocalization.choose(
                english: "Maximum heart rate", norwegian: "Makspuls"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .dateOfBirth: return "calendar"
        case .healthSex: return "person.fill"
        case .weight: return "scalemass.fill"
        case .height: return "ruler.fill"
        case .maximumHeartRate: return "heart.circle.fill"
        }
    }
}

struct PersonalHealthProfileView: View {
    let opensMaximumHeartRate: Bool
    init(opensMaximumHeartRate: Bool = false) { self.opensMaximumHeartRate = opensMaximumHeartRate }
    @State private var didOpenInitialField = false
    @ObservedObject private var profileSync = ATHLTHHealthProfileSyncStore.shared
    @State private var showingProfileSyncConsent = false
    @State private var showingProfileSyncRevoke = false
    @State private var showingProfileSyncConflict = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var session: AppSessionStore
    // The app injects this same shared manager. Profile editing only needs
    // its narrow authorization flag, not every workout/recovery publication.
    private var health: HealthKitManager { .shared }
    @State private var healthAuthorizationRequested = false
    @State private var healthAuthorizationReviewNeeded = false
    @State private var healthAuthorizationChecked = false
    @State private var healthConnectionError: String?
    @EnvironmentObject private var settings: AppSettingsStore

    @State private var includeDateOfBirth = false
    @State private var dateOfBirth =
        Calendar.current.date(byAdding: .year, value: -30, to: Date()) ?? Date()
    @State private var includeSex = false
    @State private var healthSex: HealthSex = .preferNotToSay
    @State private var includeWeight = false
    @State private var weightKilograms = 75.0
    @State private var includeHeight = false
    @State private var heightCentimeters = 180.0
    @State private var includeMaximumHeartRate = false
    @State private var maximumHeartRateBPM = 190
    @State private var maximumHeartRateIsEstimated = false
    @State private var maximumHeartRateUsesWorkoutPeak = false
    @State private var maximumHeartRateWorkoutID: UUID?
    @State private var maximumHeartRateWorkoutDate: Date?
    @State private var workoutHeartRatePeaks: [ATHLTHWorkoutHeartRatePeak] = []
    @State private var loadingWorkoutHeartRatePeaks = false
    @State private var workoutHeartRatePeakError: String?

    @State private var editingField: HealthProfileField?
    @State private var refreshingAppleHealth = false
    @State private var showingHealthProfileSaveError = false
    @State private var appleProfileValueMessage: String?
    @State private var refreshingAppleProfileField = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                sourceSection
                detailsSection
                privateProfileSyncSection
                ATHLTHPrivateProfileDetailsView()
                privacySection
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 120)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(
            LinearGradient(
                colors: [
                    ATHLTHTheme.canvasTop,
                    Color.white,
                    ATHLTHTheme.canvasBottom
                ],
                startPoint: .top,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Health & training profile", norwegian: "Helse- og treningsprofil"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            updateHealthConnectionState()
            loadFromSession()
            profileSync.schedule(session: session)
            if opensMaximumHeartRate && !didOpenInitialField {
                didOpenInitialField = true
                editingField = .maximumHeartRate
            }
        }
        .task(id: settings.appleHealthIntegrationEnabled) {
            if settings.appleHealthIntegrationEnabled { _ = await health.restoreAuthorizationStateFromSystem() }
            updateHealthConnectionState()
        }
        .onReceive(health.$authorizationStatusChecked) { checked in
            healthAuthorizationChecked = checked
            healthAuthorizationRequested = settings.appleHealthIntegrationEnabled && health.hasRequestedAuthorization
        }
        .onReceive(health.$authorizationReviewNeeded) { review in
            healthAuthorizationReviewNeeded = settings.appleHealthIntegrationEnabled && review
        }
        .onChange(of: session.onboardingProfile) { _, _ in
            // The overview follows the saved profile, but an open editor
            // must not lose unsaved user input to an asynchronous update.
            if editingField == nil { loadFromSession() }
        }
        .onChange(of: session.profile.userID) { _, _ in
            editingField = nil
            loadFromSession()
        }
        .sheet(item: $editingField, onDismiss: { loadFromSession() }) { field in
            healthEditor(for: field)
                .presentationDetents(field == .maximumHeartRate ? [.large] : [.medium, .large])
                .alert(ATHLTHLocalization.choose(english: "Could not save", norwegian: "Kunne ikke lagre"),
                    isPresented: $showingHealthProfileSaveError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(session.trainingStorageError ?? ATHLTHLocalization.choose(
                        english: "Please try again.", norwegian: "Prøv igjen."))
                }
        }
    }

    private var privateProfileSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(ATHLTHLocalization.choose(english: "PRIVATE ACCOUNT SYNC", norwegian: "PRIVAT KONTOSYNKRONISERING"))
            ATHLTHCard {
                VStack(alignment: .leading, spacing: 12) {
                    Label(ATHLTHLocalization.choose(english: "Health profile across devices", norwegian: "Helseprofil på tvers av enheter"),
                          systemImage: "lock.shield")
                        .font(.headline)
                    Text(ATHLTHLocalization.choose(
                        english: "Apple Health profile values stay on your device. Manually saved values and your chosen maximum heart rate can follow your ATHLTH account. This is separate from Apple Health permissions and AI sharing.",
                        norwegian: "Profilverdier fra Apple Health blir på enheten. Manuelt lagrede verdier og valgt makspuls kan følge ATHLTH-kontoen din. Dette er separat fra Apple Health-tillatelser og AI-deling."))
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    if profileSync.isBusy { ProgressView() }
                    if !profileSync.status.isEmpty {
                        Text(profileSync.status).font(.caption)
                    }
                    if profileSync.pendingRevocation {
                        Button(ATHLTHLocalization.choose(english: "Retry removal", norwegian: "Prøv å fjerne serverkopien igjen")) {
                            Task { await profileSync.perform(.automatic, session: session) }
                        }
                    } else if profileSync.enabled {
                        if profileSync.hasConflict {
                            Button(ATHLTHLocalization.choose(english: "Resolve different values", norwegian: "Avklar ulike profilverdier")) {
                                showingProfileSyncConflict = true
                            }
                        }
                        Button(ATHLTHLocalization.choose(english: "Sync now", norwegian: "Synkroniser nå")) {
                            Task { await profileSync.perform(.automatic, session: session) }
                        }
                        Button(ATHLTHLocalization.choose(english: "Disable and remove server copy", norwegian: "Slå av og fjern serverkopi"), role: .destructive) {
                            showingProfileSyncRevoke = true
                        }
                    } else {
                        Button(ATHLTHLocalization.choose(english: "Enable private sync", norwegian: "Aktiver privat synkronisering")) {
                            showingProfileSyncConsent = true
                        }
                    }
                }
                .disabled(profileSync.isBusy || !session.signedIn || session.previewModeEnabled)
            }
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Allow private health profile sync?", norwegian: "Tillat privat synkronisering av helseprofil?"),
                            isPresented: $showingProfileSyncConsent, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "I consent – enable sync", norwegian: "Jeg samtykker – aktiver")) {
                Task { await profileSync.perform(.enable, session: session) }
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "I consent to ATHLTH storing manually saved birth date, calculation sex, height, weight and my chosen maximum heart rate (including source ID/date if selected) on its Supabase server for synchronization across devices signed into my account. Imported Apple Health profile values and raw samples are not copied by this feature. Optional; withdraw in this menu at any time. Local values remain available.",
                norwegian: "Jeg samtykker til at ATHLTH lagrer manuelt registrert fødselsdato, kjønn for helseberegninger, høyde, vekt og valgt makspuls (inkludert øktkildens ID/dato hvis valgt) på Supabase-serveren for synkronisering mellom enheter innlogget på kontoen min. Importerte Apple Health-profilverdier og råmålinger kopieres ikke av funksjonen. Frivillig; samtykket kan trekkes tilbake her når som helst. Lokale verdier beholdes."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Turn off account sync?", norwegian: "Slå av kontosynkronisering?"),
                            isPresented: $showingProfileSyncRevoke, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Remove server copy", norwegian: "Fjern serverkopi"), role: .destructive) {
                Task { await profileSync.perform(.revoke, session: session) }
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Your local profile stays. Other devices stop syncing when they reconnect. Removal requires a connection.",
                norwegian: "Lokal profil beholdes. Andre enheter slutter å synkronisere når de kobler til igjen. Fjerning krever nettforbindelse."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Which profile should be kept?", norwegian: "Hvilken profil skal beholdes?"),
                            isPresented: $showingProfileSyncConflict, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Keep this device's values", norwegian: "Behold denne enhetens verdier")) {
                Task { await profileSync.perform(.useLocal, session: session) }
            }
            Button(ATHLTHLocalization.choose(english: "Use account values", norwegian: "Bruk kontoens verdier")) {
                Task { await profileSync.perform(.useRemote, session: session) }
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "This resolves the account-synced values only. Apple Health values stay local unless an explicit account value overrides the same field. Older values with unknown sources are not uploaded.", norwegian: "Valget gjelder kun kontosynkroniserte verdier. Apple Health-verdier forblir lokale med mindre en uttrykkelig kontoverdi overstyrer samme felt. Eldre verdier med ukjent kilde lastes ikke opp."))
        }
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(ATHLTHLocalization.choose(english: "APPLE HEALTH SOURCE", norwegian: "APPLE HEALTH-KILDE"))

            ATHLTHCard {
                HStack(spacing: 14) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.pink)
                        .frame(width: 46, height: 46)
                        .background(
                            Color.pink.opacity(0.10),
                            in: RoundedRectangle(
                                cornerRadius: 14,
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Apple Health")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTheme.primaryText)

                        Text(sourceTitle)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }

                    Spacer()

                    if refreshingAppleHealth {
                        ProgressView()
                            .tint(ATHLTHTheme.premiumGold)
                    } else {
                        Image(
                            systemName: healthAuthorizationRequested
                                ? "checkmark.circle.fill"
                                : "circle"
                        )
                        .font(.title3)
                        .foregroundStyle(
                            healthAuthorizationRequested
                                ? ATHLTHTheme.premiumGold
                                : Color.secondary.opacity(0.5)
                        )
                    }
                }

                Divider()
                    .padding(.vertical, 12)

                Button {
                    refreshFromAppleHealth()
                } label: {
                    HStack {
                        Label(
                            healthAuthorizationReviewNeeded
                                ? ATHLTHLocalization.choose(english: "Review Apple Health permissions", norwegian: "Gjennomgå Apple Health-tillatelser")
                                : healthAuthorizationRequested
                                    ? ATHLTHLocalization.choose(english: "Refresh Apple Health", norwegian: "Oppdater Apple Health")
                                    : ATHLTHLocalization.choose(english: "Connect Apple Health", norwegian: "Koble til Apple Health"),
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                        .font(.subheadline.weight(.semibold))

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                }
                .buttonStyle(.plain)
                .disabled(refreshingAppleHealth)
                if let healthConnectionError {
                    Text(healthConnectionError).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                }

                Text(
                    ATHLTHLocalization.choose(
                        english: "ATHLTH uses only profile values Apple Health makes available. You can add or edit missing values below.",
                        norwegian: "ATHLTH bruker bare profilverdier Apple Health gjør tilgjengelige. Du kan legge til eller endre manglende verdier nedenfor."
                    )
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            }
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(ATHLTHLocalization.choose(english: "HEALTH DETAILS", norwegian: "HELSEOPPLYSNINGER"))

            ATHLTHCard {
                healthDetailRow(
                    .dateOfBirth,
                    value: dateOfBirthDisplay,
                    isSet: includeDateOfBirth
                )

                Divider().padding(.leading, 48)

                healthDetailRow(
                    .healthSex,
                    value: includeSex ? healthSex.title : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"),
                    isSet: includeSex
                )

                Divider().padding(.leading, 48)

                healthDetailRow(
                    .weight,
                    value: includeWeight ? weightDisplay : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"),
                    isSet: includeWeight
                )

                Divider().padding(.leading, 48)

                healthDetailRow(
                    .height,
                    value: includeHeight ? heightDisplay : ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til"),
                    isSet: includeHeight
                )

                Divider().padding(.leading, 48)

                healthDetailRow(
                    .maximumHeartRate,
                    value: savedMaximumHeartRateDisplay,
                    isSet: session.onboardingProfile?.maximumHeartRateBPM != nil
                )
            }

            Text(
                ATHLTHLocalization.choose(
                    english: "These values are used only for ATHLTH health and training calculations. A known maximum heart rate becomes the source of truth for heart-rate zones and workout alerts. They are not shown on your public profile.",
                    norwegian: "Verdiene brukes bare til helse- og treningsberegninger i ATHLTH. Lagret makspuls styrer pulssoner og øktvarsler. Opplysningene vises ikke på den offentlige profilen din."
                )
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .padding(.horizontal, 6)
        }
    }

    private var privacySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(ATHLTHLocalization.choose(english: "PRIVACY", norwegian: "PERSONVERN"))

            ATHLTHCard {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.premiumGold)
                        .frame(width: 44, height: 44)
                        .background(
                            ATHLTHTheme.premiumGoldSoft,
                            in: RoundedRectangle(
                                cornerRadius: 14,
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 5) {
                        Text(ATHLTHLocalization.choose(english: "Private health profile", norwegian: "Privat helseprofil"))
                            .font(.headline)
                            .foregroundStyle(ATHLTHTheme.primaryText)

                        Text(
                            ATHLTHLocalization.choose(
                                english: "Date of birth, sex, weight, height and maximum heart rate stay private. Sharing health metrics always requires a separate explicit action.",
                                norwegian: "Fødselsdato, kjønn, vekt, høyde og makspuls er private. Deling av helsedata krever alltid et eget, uttrykkelig valg."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .tracking(2.4)
            .foregroundStyle(ATHLTHTheme.premiumGold.opacity(0.82))
            .padding(.leading, 16)
    }

    private var savedMaximumHeartRateDisplay: String {
        guard let profile = session.onboardingProfile,
              let bpm = profile.maximumHeartRateBPM else {
            return ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til")
        }
        let suffix = profile.maximumHeartRateUsesWorkoutPeak == true
            ? ATHLTHLocalization.choose(english: " · Workout", norwegian: " · Økt")
            : profile.maximumHeartRateIsEstimated == true
                ? ATHLTHLocalization.choose(english: " · Est.", norwegian: " · Est.") : ""
        return "\(bpm) bpm" + suffix
    }

    private func healthValueSourceLabel(_ field: HealthProfileField) -> String? {
        guard let source = session.onboardingProfile?.resolvedHealthFieldSources[field.rawValue] else { return nil }
        switch source {
        case .appleHealth: return "Apple Health"
        case .manual: return ATHLTHLocalization.choose(english: "Manual", norwegian: "Manuelt")
        case .account: return ATHLTHLocalization.choose(english: "ATHLTH account", norwegian: "ATHLTH-konto")
        case .localUnknown: return ATHLTHLocalization.choose(english: "Stored locally", norwegian: "Lagret lokalt")
        }
    }

    private func healthDetailRow(
        _ field: HealthProfileField,
        value: String,
        isSet: Bool
    ) -> some View {
        Button {
            loadFromSession()
            appleProfileValueMessage = nil
            editingField = field
        } label: {
            HStack(spacing: 12) {
                Image(systemName: field.systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                    .frame(width: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(field.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    if isSet, let source = healthValueSourceLabel(field) {
                        Text(source).font(.caption2)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }

                Spacer(minLength: 10)

                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(
                        isSet
                            ? ATHLTHTheme.primaryText
                            : ATHLTHTheme.premiumGold
                    )
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func healthEditor(
        for field: HealthProfileField
    ) -> some View {
        NavigationStack {
            Form {
                Section {
                    switch field {
                    case .dateOfBirth:
                        DatePicker(
                            ATHLTHLocalization.choose(english: "Date of birth", norwegian: "Fødselsdato"),
                            selection: $dateOfBirth,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .datePickerStyle(.graphical)

                    case .healthSex:
                        Picker(
                            ATHLTHLocalization.choose(english: "Sex for health calculations", norwegian: "Kjønn for helseberegninger"),
                            selection: $healthSex
                        ) {
                            ForEach(HealthSex.allCases) { value in
                                Text(value.title).tag(value)
                            }
                        }
                        .pickerStyle(.inline)

                    case .weight:
                        VStack(spacing: 18) {
                            Text(weightDisplay)
                                .font(.system(size: 34, weight: .bold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)

                            Stepper(
                                settings.measurementPreference == .metric
                                    ? ATHLTHLocalization.choose(english: "Adjust by 0.5 kg", norwegian: "Juster med 0,5 kg")
                                    : ATHLTHLocalization.choose(english: "Adjust by 1 lb", norwegian: "Juster med 1 pund"),
                                value: weightBinding,
                                in: weightRange,
                                step: settings.measurementPreference == .metric
                                    ? 0.5
                                    : 1
                            )
                        }
                        .padding(.vertical, 8)

                    case .height:
                        VStack(spacing: 18) {
                            Text(heightDisplay)
                                .font(.system(size: 34, weight: .bold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)

                            Stepper(
                                settings.measurementPreference == .metric
                                    ? ATHLTHLocalization.choose(english: "Adjust by 1 cm", norwegian: "Juster med 1 cm")
                                    : ATHLTHLocalization.choose(english: "Adjust by 1 in", norwegian: "Juster med 1 tomme"),
                                value: heightBinding,
                                in: heightRange,
                                step: 1
                            )
                        }
                        .padding(.vertical, 8)

                    case .maximumHeartRate:
                        VStack(alignment: .leading, spacing: 18) {
                            VStack(spacing: 5) {
                                Text("\(maximumHeartRateBPM) bpm")
                                    .font(.system(size: 34, weight: .bold))
                                    .monospacedDigit()

                                Text(maximumHeartRateUsesWorkoutPeak
                                    ? ATHLTHLocalization.choose(
                                        english: "Highest recorded workout pulse",
                                        norwegian: "Høyeste registrerte treningspuls"
                                      )
                                    : maximumHeartRateIsEstimated
                                        ? ATHLTHLocalization.choose(
                                            english: "Estimated maximum heart rate",
                                            norwegian: "Estimert makspuls"
                                          )
                                    : includeMaximumHeartRate
                                        ? ATHLTHLocalization.choose(
                                            english: "Manually entered value",
                                            norwegian: "Manuelt oppgitt verdi"
                                          )
                                        : ATHLTHLocalization.choose(
                                            english: "Not saved yet",
                                            norwegian: "Ikke lagret ennå"
                                          ))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                            .frame(maxWidth: .infinity)

                            Stepper(
                                ATHLTHLocalization.choose(
                                    english: "Adjust by 1 bpm",
                                    norwegian: "Juster med 1 slag/min"
                                ),
                                value: manualMaximumHeartRateBinding,
                                in: 100...240,
                                step: 1
                            )

                            VStack(alignment: .leading, spacing: 10) {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Your Z1–Z5 pulse ranges",
                                        norwegian: "Dine pulsområder Z1–Z5"
                                    ),
                                    systemImage: "heart.text.square"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.premiumGold)

                                ForEach(1...5, id: \.self) { zone in
                                    if let range = ATHLTHHeartRateZones.range(
                                        for: zone,
                                        maximumBPM: Double(maximumHeartRateBPM)
                                    ) {
                                        HStack {
                                            Text("Z\(zone)")
                                                .font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text("\(range.lowerBound)–\(range.upperBound) bpm")
                                                .font(.subheadline.monospacedDigit())
                                        }
                                    }
                                }
                                if let combined = ATHLTHHeartRateZones.range(
                                    from: 1, through: 2,
                                    maximumBPM: Double(maximumHeartRateBPM)
                                ) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Example Z1–Z2: \(combined.lowerBound)–\(combined.upperBound) bpm.",
                                        norwegian: "Eksempel Z1–Z2: \(combined.lowerBound)–\(combined.upperBound) slag/min."
                                    ))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ATHLTHTheme.premiumGold)
                                }
                                Text(ATHLTHLocalization.choose(
                                    english: "Preview calculated from the value above. Saved HRmax drives targets on iPhone, Watch and iPad. Age-based values are only estimates.",
                                    norwegian: "Forhåndsvisning beregnet fra tallet over. Lagret makspuls brukes som grunnlag for øktmål på iPhone, Watch og iPad. Aldersberegninger er kun estimater."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                            .padding(14)
                            .background(
                                ATHLTHTheme.premiumGold.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                            .accessibilityIdentifier("athlth-profile-hrmax-zone-preview")

                            maximumHeartRateSourceCards
                        }
                        .padding(.vertical, 8)
                    }
                }

                if field != .maximumHeartRate, settings.appleHealthIntegrationEnabled, healthAuthorizationRequested {
                    Section {
                        Button {
                            Task { await useAppleHealthValue(field) }
                        } label: {
                            if refreshingAppleProfileField { ProgressView() }
                            else { Label(ATHLTHLocalization.choose(english: "Use Apple Health value", norwegian: "Bruk verdi fra Apple Health"), systemImage: "heart.text.square") }
                        }
                        .disabled(refreshingAppleProfileField)
                        if let appleProfileValueMessage {
                            Text(appleProfileValueMessage).font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    } footer: {
                        Text(ATHLTHLocalization.choose(english: "Saving a manual value overrides Apple Health until you choose this source again.", norwegian: "En manuelt lagret verdi overstyrer Apple Health til du velger denne kilden igjen."))
                    }
                }

                if isFieldSet(field) {
                    Section {
                        Button(ATHLTHLocalization.choose(english: "Remove value", norwegian: "Fjern verdi"), role: .destructive) {
                            remove(field)
                        }
                    }
                }
            }
            .athlthBrandedForm()
            .tint(ATHLTHTheme.premiumGold)
            .navigationTitle(field.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                        loadFromSession()
                        editingField = nil
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                        setFieldIncluded(field)
                        if persistManualDetails(field) { editingField = nil }
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                guard field == .maximumHeartRate else { return }
                await refreshWorkoutHeartRatePeaks()
            }
        }
    }

    /// Keep the two optional HRmax sources compact and equally weighted.
    /// Choosing either only updates the editor's draft until Save is tapped.
    private var maximumHeartRateSourceCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ATHLTHLocalization.choose(
                english: "CHOOSE A SOURCE",
                norwegian: "VELG KILDE"
            ))
            .font(.caption2.weight(.bold))
            .tracking(1.3)
            .foregroundStyle(ATHLTHTheme.mutedText)

            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            layout {
                estimatedHeartRateSourceCard
                recentWorkoutHeartRateSourceCard
            }

            Text(ATHLTHLocalization.choose(
                english: "Age is a population estimate. Workout pulse is the highest registered value during the past 12 months, not a verified physiological maximum. Sensor errors are possible.",
                norwegian: "Alder gir et befolkningsestimat. Treningspuls er høyeste registrerte verdi de siste 12 månedene, ikke en testet makspuls. Sensorfeil kan forekomme."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("athlth-hrmax-source-choices")
    }

    private var estimatedHeartRateSourceCard: some View {
        let estimate = maximumHeartRateEstimate
        let selected = maximumHeartRateIsEstimated
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                Text(ATHLTHLocalization.choose(
                    english: "AGE ESTIMATE", norwegian: "ALDERSBASERT"
                ))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ATHLTHTheme.premiumGold)
                }
            }
            .font(.system(size: 10, weight: .semibold))

            Text(estimate.map { "\($0.beatsPerMinute) bpm" } ?? "—")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
                .minimumScaleFactor(0.75)
                .lineLimit(1)

            Text(estimate.map {
                ATHLTHLocalization.choose(
                    english: "Estimated for age \($0.ageYears)",
                    norwegian: "Estimat for \($0.ageYears) år"
                )
            } ?? ATHLTHLocalization.choose(
                english: "Add date of birth",
                norwegian: "Legg inn fødselsdato"
            ))
            .font(.caption2)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Button {
                guard let estimate else { return }
                maximumHeartRateBPM = estimate.beatsPerMinute
                includeMaximumHeartRate = true
                maximumHeartRateIsEstimated = true
                maximumHeartRateUsesWorkoutPeak = false
                maximumHeartRateWorkoutID = nil
                maximumHeartRateWorkoutDate = nil
            } label: {
                Text(selected
                    ? ATHLTHLocalization.choose(
                        english: "Selected", norwegian: "Valgt"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Use estimate", norwegian: "Bruk estimat"
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(
                        ATHLTHTheme.premiumGold,
                        in: RoundedRectangle(cornerRadius: 12)
                    )
            }
            .buttonStyle(.plain)
            .disabled(estimate == nil || selected)
            .accessibilityIdentifier("athlth-use-estimated-hrmax")
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .background(
            ATHLTHTheme.premiumGold.opacity(selected ? 0.17 : 0.08),
            in: RoundedRectangle(cornerRadius: 18)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    ATHLTHTheme.premiumGold.opacity(selected ? 0.55 : 0.08),
                    lineWidth: selected ? 1.4 : 0.8
                )
        }
    }

    private var recentWorkoutHeartRateSourceCard: some View {
        let best = workoutHeartRatePeaks.first
        let selected = maximumHeartRateUsesWorkoutPeak
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                Text(ATHLTHLocalization.choose(
                    english: "WORKOUTS",
                    norwegian: "TRENINGSØKTER"
                ))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                Spacer(minLength: 0)
                if loadingWorkoutHeartRatePeaks {
                    ProgressView().controlSize(.mini)
                } else {
                    Button {
                        Task { await refreshWorkoutHeartRatePeaks(force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                    .disabled(!healthAuthorizationRequested)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Refresh recorded pulse",
                        norwegian: "Oppdater registrert puls"
                    ))
                }
            }
            .font(.system(size: 10, weight: .semibold))

            Text(best.map { "\($0.beatsPerMinute) bpm" } ?? "—")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ATHLTHTheme.primaryText)
                .minimumScaleFactor(0.75)
                .lineLimit(1)

            Text(ATHLTHLocalization.choose(
                english: "Last 12 months",
                norwegian: "Siste 12 måneder"
            ))
            .font(.caption2.weight(.medium))
            .foregroundStyle(ATHLTHTheme.mutedText)

            if let best {
                Text(best.workoutDate, format: .dateTime.day().month(.abbreviated).year())
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text(workoutHeartRatePeakError ??
                    ATHLTHLocalization.choose(
                        english: loadingWorkoutHeartRatePeaks
                            ? "Checking workouts…"
                            : "No recorded pulse in this period",
                        norwegian: loadingWorkoutHeartRatePeaks
                            ? "Sjekker økter …"
                            : "Ingen pulsdata i perioden"
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Button {
                guard let best else { return }
                maximumHeartRateBPM = best.beatsPerMinute
                includeMaximumHeartRate = true
                maximumHeartRateIsEstimated = false
                maximumHeartRateUsesWorkoutPeak = true
                maximumHeartRateWorkoutID = best.workoutID
                maximumHeartRateWorkoutDate = best.workoutDate
            } label: {
                Text(selected && best != nil
                    ? ATHLTHLocalization.choose(
                        english: "Auto selected", norwegian: "Auto valgt"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Use & update", norwegian: "Bruk · auto"
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(
                        ATHLTHTheme.premiumGold,
                        in: RoundedRectangle(cornerRadius: 12)
                    )
            }
            .buttonStyle(.plain)
            .disabled(best == nil || selected && maximumHeartRateWorkoutID == best?.workoutID)
            .accessibilityIdentifier("athlth-use-workout-hrmax")
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .background(
            ATHLTHTheme.premiumGold.opacity(selected ? 0.17 : 0.08),
            in: RoundedRectangle(cornerRadius: 18)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    ATHLTHTheme.premiumGold.opacity(selected ? 0.55 : 0.08),
                    lineWidth: selected ? 1.4 : 0.8
                )
        }
    }

    private func refreshWorkoutHeartRatePeaks(force: Bool = false) async {
        guard !loadingWorkoutHeartRatePeaks else { return }
        loadingWorkoutHeartRatePeaks = true
        workoutHeartRatePeakError = nil
        defer { loadingWorkoutHeartRatePeaks = false }
        do {
            workoutHeartRatePeaks = try await health
                .highestRecordedWorkoutHeartRates(forceRefresh: force)
            // Auto mode follows the rolling twelve-month peak. A source
            // that ages out can be replaced by a lower, newer recorded peak.
            // The session method never changes manual or age-based values.
            if let best = workoutHeartRatePeaks.first {
                session.adoptHigherWorkoutHeartRatePeak(best)
                if maximumHeartRateUsesWorkoutPeak,
                   session.onboardingProfile?.maximumHeartRateUsesWorkoutPeak == true,
                   let saved = session.onboardingProfile,
                   let savedBPM = saved.maximumHeartRateBPM {
                    maximumHeartRateBPM = savedBPM
                    maximumHeartRateWorkoutID = saved.maximumHeartRateWorkoutID
                    maximumHeartRateWorkoutDate = saved.maximumHeartRateWorkoutDate
                }
            }
        } catch {
            workoutHeartRatePeakError = ATHLTHLocalization.choose(
                english: "Couldn't read workout heart rates. Check Health access and retry.",
                norwegian: "Kunne ikke lese treningspuls. Sjekk Helse-tilgang og prøv igjen."
            )
        }
    }

    private var maximumHeartRateEstimate: ATHLTHMaximumHeartRateEstimator.Result? {
        guard includeDateOfBirth else { return nil }
        return ATHLTHMaximumHeartRateEstimator.estimate(
            dateOfBirth: dateOfBirth,
            healthSex: includeSex ? healthSex : nil
        )
    }

    /// Any adjustment makes the value user-specified, not automatically estimated.
    private var manualMaximumHeartRateBinding: Binding<Int> {
        Binding(
            get: { maximumHeartRateBPM },
            set: {
                maximumHeartRateBPM = $0
                includeMaximumHeartRate = true
                maximumHeartRateIsEstimated = false
                maximumHeartRateUsesWorkoutPeak = false
                maximumHeartRateWorkoutID = nil
                maximumHeartRateWorkoutDate = nil
            }
        )
    }

    private func updateHealthConnectionState() {
        healthAuthorizationRequested = settings.appleHealthIntegrationEnabled && health.hasRequestedAuthorization
        healthAuthorizationReviewNeeded = settings.appleHealthIntegrationEnabled && health.authorizationReviewNeeded
        healthAuthorizationChecked = health.authorizationStatusChecked
    }

    private var sourceTitle: String {
        if !settings.appleHealthIntegrationEnabled {
            return ATHLTHLocalization.choose(english: "Paused", norwegian: "Satt på pause")
        }
        if !health.healthDataAvailable {
            return ATHLTHLocalization.choose(english: "Not available on this device", norwegian: "Ikke tilgjengelig på denne enheten")
        }
        if healthAuthorizationReviewNeeded {
            return ATHLTHLocalization.choose(english: "Configured · review permissions", norwegian: "Konfigurert · gjennomgå tillatelser")
        }
        if healthAuthorizationRequested {
            return ATHLTHLocalization.choose(english: "Configured", norwegian: "Konfigurert")
        }
        return healthAuthorizationChecked
            ? ATHLTHLocalization.choose(english: "Connect to Apple Health", norwegian: "Koble til Apple Health")
            : ATHLTHLocalization.choose(english: "Checking connection…", norwegian: "Kontrollerer tilkobling…")
    }

    private var dateOfBirthDisplay: String {
        guard includeDateOfBirth else { return ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til") }
        return dateOfBirth.formatted(
            .dateTime
                .day()
                .month(.abbreviated)
                .year()
        )
    }

    private var weightBinding: Binding<Double> {
        Binding(
            get: {
                settings.measurementPreference == .metric
                    ? weightKilograms
                    : weightKilograms * 2.2046226218
            },
            set: { newValue in
                weightKilograms =
                    settings.measurementPreference == .metric
                    ? newValue
                    : newValue / 2.2046226218
            }
        )
    }

    private var weightRange: ClosedRange<Double> {
        settings.measurementPreference == .metric
            ? 30...250
            : 66...551
    }

    private var weightDisplay: String {
        settings.measurementPreference.weight(
            fromKilograms: weightKilograms
        )
    }

    private var heightBinding: Binding<Double> {
        Binding(
            get: {
                settings.measurementPreference == .metric
                    ? heightCentimeters
                    : heightCentimeters / 2.54
            },
            set: { newValue in
                heightCentimeters =
                    settings.measurementPreference == .metric
                    ? newValue
                    : newValue * 2.54
            }
        )
    }

    private var heightRange: ClosedRange<Double> {
        settings.measurementPreference == .metric
            ? 120...230
            : 47...91
    }

    private var heightDisplay: String {
        if settings.measurementPreference == .metric {
            return "\(Int(heightCentimeters.rounded())) cm"
        }

        let totalInches = Int((heightCentimeters / 2.54).rounded())
        return "\(totalInches / 12) ft \(totalInches % 12) in"
    }

    private func refreshFromAppleHealth() {
        guard !refreshingAppleHealth else { return }
        refreshingAppleHealth = true
        healthConnectionError = nil
        let owner = session.profile.userID

        Task {
            defer {
                refreshingAppleHealth = false
                updateHealthConnectionState()
            }

            settings.appleHealthIntegrationEnabled = true
            let restored = await health.restoreAuthorizationStateFromSystem()
            guard !Task.isCancelled, session.signedIn, owner == session.profile.userID else { return }
            // Request permissions only for an explicit user action; after a
            // reconnect also resume ordinary dashboard and inbox updates.
            if !restored || health.authorizationReviewNeeded {
                await health.requestAuthorization()
                if let error = health.authorizationError { healthConnectionError = error; return }
                guard !Task.isCancelled, owner == session.profile.userID else { return }
                await health.completeAuthorizationSetup()
                // Resume the dashboard and import inbox after explicit setup,
                // not just the personal profile fields.
                await health.configureBackgroundSync(allowed: settings.backgroundHealthSyncEnabled)
                await health.refreshIfStale(maxAge: 0)
            } else {
                await health.refreshPersonalDetails()
                if !health.hasCompletedHealthReadThisLaunch {
                    await health.refreshIfStale(maxAge: 0)
                }
            }

            guard !Task.isCancelled, session.signedIn, owner == session.profile.userID else { return }
            if health.personalDetails.hasAnyValue {
                session.mergePersonalDetailsFromAppleHealth(
                    health.personalDetails
                )
            }

            if editingField == nil { loadFromSession() }
        }
    }

    @MainActor
    private func useAppleHealthValue(_ field: HealthProfileField) async {
        guard let valueField = HealthProfileValueField(rawValue: field.rawValue),
              valueField != .maximumHeartRate, session.signedIn,
              settings.appleHealthIntegrationEnabled, health.hasRequestedAuthorization else { return }
        let owner = session.profile.userID
        refreshingAppleProfileField = true
        appleProfileValueMessage = nil
        defer { refreshingAppleProfileField = false }
        await health.refreshPersonalDetails()
        guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
              editingField == field, settings.appleHealthIntegrationEnabled else { return }
        let incoming = health.personalDetails
        guard incoming.hasValue(valueField) else {
            appleProfileValueMessage = ATHLTHLocalization.choose(english: "No value available from Apple Health. Your saved value is unchanged.", norwegian: "Ingen verdi tilgjengelig fra Apple Health. Lagret verdi er uendret.")
            return
        }
        var values = session.onboardingProfile?.healthBasics ?? .empty
        var sources = session.onboardingProfile?.resolvedHealthFieldSources ?? [:]
        values.copy(valueField, from: incoming)
        sources[field.rawValue] = .appleHealth
        session.updatePersonalDetails(values, source: .mixed, fieldSources: sources)
        guard session.checkpointTrainingContent() else {
            showingHealthProfileSaveError = true
            return
        }
        editingField = nil
    }

    @discardableResult
    private func persistManualDetails(_ field: HealthProfileField) -> Bool {
        // Apply only the field the user edited, using the latest saved
        // profile. An older editor must never clear an unrelated HRmax.
        var manualDetails = session.onboardingProfile?.healthBasics ?? .empty
        switch field {
        case .dateOfBirth: manualDetails.dateOfBirth = includeDateOfBirth ? dateOfBirth : nil
        case .healthSex: manualDetails.healthSex = includeSex ? healthSex : nil
        case .weight: manualDetails.weightKilograms = includeWeight ? weightKilograms : nil
        case .height: manualDetails.heightCentimeters = includeHeight ? heightCentimeters : nil
        case .maximumHeartRate:
            manualDetails.maximumHeartRateBPM = includeMaximumHeartRate ? maximumHeartRateBPM : nil
            manualDetails.maximumHeartRateIsEstimated = includeMaximumHeartRate ? maximumHeartRateIsEstimated : nil
            manualDetails.maximumHeartRateUsesWorkoutPeak = includeMaximumHeartRate ? maximumHeartRateUsesWorkoutPeak : nil
            manualDetails.maximumHeartRateWorkoutID = includeMaximumHeartRate && maximumHeartRateUsesWorkoutPeak ? maximumHeartRateWorkoutID : nil
            manualDetails.maximumHeartRateWorkoutDate = includeMaximumHeartRate && maximumHeartRateUsesWorkoutPeak ? maximumHeartRateWorkoutDate : nil
        }
        // Recompute only an explicitly chosen age estimate, never manual HRmax.
        if manualDetails.maximumHeartRateBPM != nil,
           manualDetails.maximumHeartRateIsEstimated == true,
           let birthDate = manualDetails.dateOfBirth,
           let estimate = ATHLTHMaximumHeartRateEstimator.estimate(
                dateOfBirth: birthDate, healthSex: manualDetails.healthSex) {
            manualDetails.maximumHeartRateBPM = estimate.beatsPerMinute
        }

        let existingSource =
            session.onboardingProfile?.personalDetailsSource ?? .none
        let keepsAppleHealthLinked =
            existingSource == .appleHealth ||
            existingSource == .mixed

        var sources = session.onboardingProfile?.resolvedHealthFieldSources ?? [:]
        if isFieldSet(field) {
            sources[field.rawValue] = .manual
        } else {
            sources.removeValue(forKey: field.rawValue)
        }
        session.updatePersonalDetails(
            manualDetails,
            source: keepsAppleHealthLinked ? .mixed : .manual,
            fieldSources: sources
        )
        // An explicit Save is a durability checkpoint, not a debounced write.
        guard session.checkpointTrainingContent() else {
            showingHealthProfileSaveError = true
            return false
        }
        loadFromSession()
        return true
    }

    private func isFieldSet(_ field: HealthProfileField) -> Bool {
        switch field {
        case .dateOfBirth: return includeDateOfBirth
        case .healthSex: return includeSex
        case .weight: return includeWeight
        case .height: return includeHeight
        case .maximumHeartRate:
            return includeMaximumHeartRate
        }
    }

    private func setFieldIncluded(_ field: HealthProfileField) {
        switch field {
        case .dateOfBirth:
            includeDateOfBirth = true
        case .healthSex:
            includeSex = true
        case .weight:
            includeWeight = true
        case .height:
            includeHeight = true
        case .maximumHeartRate:
            includeMaximumHeartRate = true
        }
    }

    private func remove(_ field: HealthProfileField) {
        switch field {
        case .dateOfBirth:
            includeDateOfBirth = false
        case .healthSex:
            includeSex = false
        case .weight:
            includeWeight = false
        case .height:
            includeHeight = false
        case .maximumHeartRate:
            includeMaximumHeartRate = false
            maximumHeartRateIsEstimated = false
            maximumHeartRateUsesWorkoutPeak = false
            maximumHeartRateWorkoutID = nil
            maximumHeartRateWorkoutDate = nil
        }

        if persistManualDetails(field) { editingField = nil }
    }

    private func loadFromSession() {
        let profile = session.onboardingProfile?.healthBasics ?? .empty

        if let value = profile.dateOfBirth {
            includeDateOfBirth = true
            dateOfBirth = value
        } else {
            includeDateOfBirth = false
        }

        if let value = profile.healthSex {
            includeSex = true
            healthSex = value
        } else {
            includeSex = false
        }

        if let value = profile.weightKilograms {
            includeWeight = true
            weightKilograms = value
        } else {
            includeWeight = false
        }

        if let value = profile.heightCentimeters {
            includeHeight = true
            heightCentimeters = value
        } else {
            includeHeight = false
        }

        if let value = profile.maximumHeartRateBPM {
            includeMaximumHeartRate = true
            maximumHeartRateBPM = value
            maximumHeartRateIsEstimated =
                profile.maximumHeartRateIsEstimated == true
            maximumHeartRateUsesWorkoutPeak =
                profile.maximumHeartRateUsesWorkoutPeak == true
            maximumHeartRateWorkoutID = profile.maximumHeartRateWorkoutID
            maximumHeartRateWorkoutDate = profile.maximumHeartRateWorkoutDate
        } else {
            includeMaximumHeartRate = false
            maximumHeartRateBPM = 190
            maximumHeartRateIsEstimated = false
            maximumHeartRateUsesWorkoutPeak = false
            maximumHeartRateWorkoutID = nil
            maximumHeartRateWorkoutDate = nil
        }
    }
}

struct ATHLTHPrivacyCenterView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore

    var onProfileLayoutChanged: ((ATHLTHProfileLayout) -> Void)? = nil
    @State private var showingProfileLayout = false
    @State private var draft: SocialPrivacySettings?
    @State private var saving = false
    @State private var saveError: String?
    @State private var showingAutoShareConsent = false
    @State private var enablingAutoShare = false
    @State private var autoShareError: String?
    @State private var showMoreSharing = false
    @State private var showingRecommendedSharingConsent = false

    var body: some View {
        ZStack {
            ATHLTHTrainDesign.canvas.ignoresSafeArea()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Button {
                        showingProfileLayout = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "slider.horizontal.3")
                            Text(tr("Customize profile", "Tilpass profil")).font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(minHeight: 44)
                        .padding(14)
                        .athlthTrainPaper()
                    }
                    .buttonStyle(.plain)
                    .disabled(!session.signedIn)

                    if let binding = draftBinding {
                        privacyPanel(
                            title: tr("Social & messages", "Sosialt og meldinger"),
                            icon: "person.2.fill"
                        ) {
                            HStack(spacing: 10) {
                                Text(tr("Profile visibility", "Profilsynlighet"))
                                    .font(.subheadline.weight(.medium))
                                Spacer(minLength: 6)
                                Picker(
                                    tr("Profile visibility", "Profilsynlighet"),
                                    selection: binding.profileVisibility
                                ) {
                                    Text(tr("Private", "Privat")).tag("private")
                                    Text(tr("Friends", "Venner")).tag("friends")
                                    Text(tr("Public", "Offentlig")).tag("public")
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .tint(ATHLTHPlanDesign.accentInk)
                            }
                            Divider().padding(.vertical, 8)
                            privacyToggle(
                                tr("Allow friend requests", "Tillat venneforespørsler"),
                                icon: "person.badge.plus",
                                isOn: binding.allowFriendRequests
                            )
                            Divider().padding(.vertical, 8)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    Text(tr("Messages from", "Meldinger fra"))
                                        .font(.subheadline.weight(.medium))
                                    Spacer(minLength: 6)
                                    Picker(
                                        tr("Messages from", "Meldinger fra"),
                                        selection: binding.allowDirectMessages
                                    ) {
                                        Text(tr("Friends + requests", "Venner + forespørsler"))
                                            .tag("requests")
                                        Text(tr("Friends only", "Kun venner")).tag("friends")
                                        Text(tr("Nobody", "Ingen")).tag("nobody")
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.menu)
                                    .tint(ATHLTHPlanDesign.accentInk)
                                }
                                Text(tr(
                                    "Message requests allow one first message. Blocking always stops messages.",
                                    "Meldingsforespørsler tillater én første melding. Blokkerte brukere kan aldri sende meldinger."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }

                        privacyPanel(
                            title: tr("Activity status", "Aktivitetsstatus"),
                            icon: "bolt.fill"
                        ) {
                            HStack(alignment: .top, spacing: 10) {
                                statusTile(
                                    title: tr("Online", "Pålogget"),
                                    icon: "circle.fill",
                                    isOn: binding.showOnlineStatus
                                )
                                statusTile(
                                    title: tr("Training", "Trener"),
                                    icon: "figure.run",
                                    isOn: binding.shareTrainingPresence
                                )
                            }
                            Text(tr(
                                "Only mutual friends see your status. Live position and heart rate are never shown here.",
                                "Kun gjensidige venner ser statusen din. Liveposisjon og puls vises ikke her."
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .padding(.top, 4)
                        }

                        privacyPanel(
                            title: tr("What others can see", "Dette kan andre se"),
                            icon: "eye.fill"
                        ) {
                            Text(tr(
                                "Recommended profile sections",
                                "Anbefalte profilseksjoner"
                            ))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            if !binding.wrappedValue.sharePerformanceStats ||
                                !binding.wrappedValue.shareGear {
                                Button {
                                    showingRecommendedSharingConsent = true
                                } label: {
                                    Label(
                                        tr("Enable recommended sharing", "Aktiver anbefalt deling"),
                                        systemImage: "checkmark.shield"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(
                                        ATHLTHPlanDesign.selectedSurface.opacity(0.55),
                                        in: RoundedRectangle(cornerRadius: 12)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                            privacyToggle(
                                tr("Performance stats", "Prestasjonsstatistikk"),
                                icon: "chart.bar.fill",
                                isOn: binding.sharePerformanceStats
                            )
                            Divider()
                            privacyToggle(
                                tr("Gear", "Utstyr"),
                                icon: "shoeprints.fill",
                                isOn: binding.shareGear
                            )
                            Divider().padding(.vertical, 5)

                            DisclosureGroup(isExpanded: $showMoreSharing) {
                                VStack(spacing: 0) {
                                    privacyToggle(
                                        tr("Trophy cabinet", "Troféskap"),
                                        icon: "trophy.fill",
                                        isOn: binding.shareTrophyCabinet
                                    )
                                    Divider()
                                    privacyToggle(
                                        tr("Running records", "Løperekorder"),
                                        icon: "figure.run",
                                        isOn: binding.shareRunningPRs
                                    )
                                    Divider()
                                    privacyToggle(
                                        tr("Strength records", "Styrkerekorder"),
                                        icon: "dumbbell.fill",
                                        isOn: binding.shareStrengthPRs
                                    )
                                    Divider()
                                    privacyToggle(
                                        tr("Workout totals", "Treningssummer"),
                                        icon: "chart.pie.fill",
                                        isOn: binding.shareWorkoutTotals
                                    )
                                }
                                .padding(.top, 8)
                            } label: {
                                HStack {
                                    Label(
                                        tr("More sharing options", "Flere delingsvalg"),
                                        systemImage: "slider.horizontal.3"
                                    )
                                    .font(.subheadline.weight(.medium))
                                    Spacer(minLength: 6)
                                    let otherCount = [
                                        binding.wrappedValue.shareTrophyCabinet,
                                        binding.wrappedValue.shareRunningPRs,
                                        binding.wrappedValue.shareStrengthPRs,
                                        binding.wrappedValue.shareWorkoutTotals
                                    ].filter { $0 }.count
                                    if otherCount > 0 {
                                        Text("\(otherCount) " + tr("on", "på"))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    }
                                }
                            }
                            .tint(ATHLTHPlanDesign.accentInk)

                            Text(tr(
                                "Performance data stays private until you enable it. Gear can default to friends for new accounts; earlier privacy choices are never reset.",
                                "Prestasjonsdata forblir private til du aktiverer deling selv. Utstyr kan være på for venner som ny kontostandard. Tidligere personvernvalg endres aldri automatisk."
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .padding(.top, 8)
                        }

                        privacyPanel(
                            title: tr("Challenges", "Utfordringer"),
                            icon: "trophy.fill"
                        ) {
                            HStack(spacing: 10) {
                                Text(tr("Invitations from", "Invitasjoner fra"))
                                    .font(.subheadline.weight(.medium))
                                Spacer(minLength: 6)
                                Picker(
                                    tr("Challenge invites", "Utfordringsinvitasjoner"),
                                    selection: binding.allowChallengeInvites
                                ) {
                                    Text(tr("Friends", "Venner")).tag("friends")
                                    Text(tr("Everyone", "Alle")).tag("everyone")
                                    Text(tr("Nobody", "Ingen")).tag("nobody")
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .tint(ATHLTHPlanDesign.accentInk)
                            }
                        }

                        if saving || saveError != nil {
                            privacyPanel(
                                title: tr("Saving", "Lagring"),
                                icon: "arrow.triangle.2.circlepath"
                            ) {
                                if saving {
                                    ProgressView(tr("Saving changes…", "Lagrer endringer…"))
                                } else if let saveError {
                                    Label(
                                        tr("Could not save", "Kunne ikke lagre"),
                                        systemImage: "exclamationmark.triangle"
                                    )
                                    .foregroundStyle(.red)
                                    Text(saveError)
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    Button(tr("Retry", "Prøv igjen")) {
                                        schedulePrivacySave()
                                    }
                                }
                            }
                        }
                    } else {
                        ProgressView(tr("Loading privacy settings…", "Laster personvern…"))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 70)
                    }

                    privacyPanel(
                        title: tr("Friends feed", "Vennefeed"),
                        icon: "person.2.wave.2.fill"
                    ) {
                        Toggle(
                            tr("Share workouts with friends by default",
                               "Del økter med venner som standard"),
                            isOn: Binding(
                                get: {
                                    guard let userID = social.currentUserID else { return false }
                                    return draft?.shareRecentActivity == true &&
                                        draft?.recentActivityVisibility != "private" &&
                                        FriendFeedSharingPreference.reviewVisibility(
                                            configured: settings.defaultActivityVisibility,
                                            profile: ProfileVisibility(rawValue: draft?.profileVisibility ?? "") ?? .privateOnly,
                                            explicitChoice: FriendFeedSharingPreference.explicitChoice(userID: userID),
                                            isNewCompletion: true
                                        ) == .friends
                                },
                                set: { wantsToShare in
                                    if wantsToShare {
                                        showingAutoShareConsent = true
                                    } else {
                                        if let userID = social.currentUserID {
                                            FriendFeedSharingPreference.setEnabled(
                                                false, userID: userID
                                            )
                                        }
                                        settings.autoPublishCompletedWorkouts = false
                                        settings.workoutSharingChoiceCompleted = true
                                        if var updated = draft {
                                            updated.shareRecentActivity = false
                                            updated.recentActivityVisibility = "private"
                                            draft = updated
                                            schedulePrivacySave()
                                        }
                                    }
                                }
                            )
                        )
                        .tint(ATHLTHPlanDesign.accentInk)
                        .disabled(enablingAutoShare || saving || draft == nil)

                        Text(tr(
                            "Friends is selected when you save a new workout. Choose Private for any individual workout. Turning this off also hides previously shared workouts. GPS and HealthKit measurements stay private.",
                            "Venner er forhåndsvalgt når du lagrer en ny økt. Velg Privat for enkeltøkter. Slår du av, skjules også tidligere delte økter. GPS og Apple Helse-målinger forblir private."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        if let autoShareError {
                            Text(autoShareError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    privacyPanel(
                        title: tr("Security", "Sikkerhet"),
                        icon: "lock.shield.fill"
                    ) {
                        NavigationLink {
                            BlockedUsersView()
                        } label: {
                            HStack {
                                Label(
                                    tr("Blocked users", "Blokkerte brukere"),
                                    systemImage: "person.crop.circle.badge.xmark"
                                )
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .frame(minHeight: 42)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 22)
                .padding(.bottom, 110)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Sharing & privacy",
            norwegian: "Deling og personvern"
        ))
        .sheet(isPresented: $showingProfileLayout) {
            NavigationStack {
                let owner = session.profile.userID
                ATHLTHProfileLayoutEditor(layout: ATHLTHProfileLayout.load(owner: owner)) { layout in
                    guard session.signedIn, session.profile.userID == owner else { return }
                    AccountLocalStorage.write(layout, name: "profileLayout", userID: owner)
                    onProfileLayoutChanged?(layout)
                }
            }
        }
        .confirmationDialog(
            tr("Share performance and gear with friends?",
               "Dele prestasjoner og utstyr med venner?"),
            isPresented: $showingRecommendedSharingConsent,
            titleVisibility: .visible
        ) {
            Button(tr("Enable for friends", "Aktiver for venner")) {
                enableRecommendedProfileSharing()
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(tr(
                "Only summary statistics and gear become available to approved friends. Your HealthKit samples, heart rate and GPS routes stay private.",
                "Bare oppsummerte prestasjoner og utstyr blir tilgjengelig for godkjente venner. Apple Helse-målinger, puls og GPS-ruter forblir private."
            ))
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Share future workouts with friends?",
                norwegian: "Dele fremtidige treningsøkter med venner?"
            ),
            isPresented: $showingAutoShareConsent,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Enable friends feed",
                norwegian: "Aktiver vennefeed"
            )) {
                Task { await enableAutomaticFriendSharing() }
            }
            Button(ATHLTHLocalization.choose(
                english: "Keep private", norwegian: "Behold privat"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Friends will be selected by default, and summaries are shared when you save. Select Private to keep a workout to yourself. Previously shared posts may become visible again.",
                norwegian: "Venner blir forhåndsvalgt, og oppsummeringen deles når du lagrer. Velg Privat for å holde en økt for deg selv. Tidligere delte innlegg kan bli synlige igjen."
            ))
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard draft == nil else { return }
            if social.privacy == nil {
                await social.refresh()
            }

            draft = social.privacy
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func privacyPanel<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .padding(.leading, 3)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ATHLTHTrainDesign.paper,
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        ATHLTHPlanDesign.warmDivider.opacity(0.68),
                        lineWidth: 0.8
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    private func privacyToggle(
        _ title: String,
        icon: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tint(ATHLTHPlanDesign.accentInk)
        .frame(minHeight: 40)
    }

    private func statusTile(
        title: String,
        icon: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(ATHLTHPlanDesign.accentInk)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 62)
        .background(
            ATHLTHPlanDesign.selectedSurface.opacity(0.53),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }

    private var draftBinding: Binding<SocialPrivacySettings>? {
        guard draft != nil else {
            return nil
        }

        return Binding(
            get: { draft! },
            set: { updated in
                guard updated != draft else { return }
                if !updated.shareRecentActivity || updated.profileVisibility == "private" {
                    if let userID = social.currentUserID {
                        FriendFeedSharingPreference.setEnabled(false, userID: userID)
                    }
                    settings.autoPublishCompletedWorkouts = false
                }
                draft = updated
                schedulePrivacySave()
            }
        )
    }

    @MainActor
    private func enableRecommendedProfileSharing() {
        guard var updated = draft else { return }
        // Explicit per-account opt-in. Never change unrelated privacy
        // choices or silently publish data from older accounts.
        updated.sharePerformanceStats = true
        updated.performanceStatsVisibility = "friends"
        updated.shareGear = true
        updated.gearVisibility = "friends"
        draft = updated
        schedulePrivacySave()
    }

    @MainActor
    private func enableAutomaticFriendSharing() async {
        guard !saving, !enablingAutoShare, var updated = draft,
              let userID = social.currentUserID,
              updated.userID == userID else { return }
        enablingAutoShare = true
        autoShareError = nil
        defer { enablingAutoShare = false }

        // This is an active opt-in, not a migration that makes old posts public.
        if updated.profileVisibility == "private" {
            updated.profileVisibility = "friends"
        }
        updated.shareRecentActivity = true
        updated.recentActivityVisibility = "friends"

        switch await social.updatePrivacy(updated) {
        case .success:
            draft = social.privacy ?? updated
            settings.defaultActivityVisibility = .friends
            settings.includeWorkoutHealthDataByDefault = false
            settings.workoutSharingChoiceCompleted = true
            FriendFeedSharingPreference.setEnabled(true, userID: userID)
            settings.autoPublishCompletedWorkouts = true
        case .failure(let error):
            FriendFeedSharingPreference.setEnabled(false, userID: userID)
            settings.autoPublishCompletedWorkouts = false
            autoShareError = error.localizedDescription
        }
    }

    @MainActor
    private func schedulePrivacySave() {
        saveError = nil
        guard !saving, draft != nil else { return }
        saving = true

        // Keep one writer alive when navigating away. Edits made during a
        // request are coalesced into the next write, never sent concurrently.
        Task { @MainActor in
            defer { saving = false }
            while let snapshot = draft {
                let result = await social.updatePrivacy(snapshot)
                if case .failure(let error) = result {
                    saveError = error.localizedDescription
                    return
                }
                guard draft == snapshot else { continue }

                // Only mirror the final confirmed values locally. This also
                // avoids triggering core-privacy observers with stale values.
                if let visibility = ProfileVisibility(rawValue: snapshot.profileVisibility) {
                    settings.profileVisibility = visibility
                }
                settings.shareTrainingPresence = snapshot.shareTrainingPresence
                await realtime.configureOnlinePresence(
                    appIsActive: true,
                    enabled: snapshot.showOnlineStatus
                )
                draft = social.privacy ?? snapshot
                return
            }
        }
    }
}

/// Health/AI processing consent belongs under Account & Security, while
/// social/profile visibility lives under Edit profile. No saved setting is
/// migrated, reset, duplicated or silently changed by this navigation split.
struct ATHLTHAccountAIConsentView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var historyConsent = false
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
    var body: some View {
        ATHLTHSettingsScreen(title: tr("AI & data consent", "AI og datasamtykker"),
                             subtitle: tr("You choose what Coach can use.", "Du velger hva Coach får bruke.")) {
            ATHLTHSettingsGroup(title: tr("ATHLTH Coach", "ATHLTH Coach")) {
                PremiumSettingsCard {
                    consentRow("clock.arrow.circlepath", tr("Training history", "Treningshistorikk"),
                               tr("Summary of up to 28 days", "Sammendrag av opptil 28 dager"),
                               Binding(get: { historyConsent }, set: { enabled in
                                   guard session.signedIn else { return }
                                   AccountLocalStorage.write(enabled, name: "coachHistoryConsent", userID: session.profile.userID)
                                   historyConsent = enabled
                               }))
                    detail(tr("When you request a plan, an optional workout summary is sent to Groq. Routes, sleep, heart rate and other raw health readings are excluded from this history summary.", "Når du ber om en plan, kan et valgfritt øktsammendrag sendes til Groq. Ruter, søvn, puls og andre rå helsemålinger er utelatt fra dette historikksammendraget."))
                    SettingsDivider()
                    consentRow("heart.text.square", tr("Health context", "Helseopplysninger"),
                               tr("Separate permission for AI", "Eget samtykke til AI"),
                               Binding(get: { session.aiHealthDataSharingEnabled }, set: { session.setAIHealthDataSharingEnabled($0) }))
                    detail(tr("If enabled, minimum relevant health context such as sleep, HRV, heart rate and workout metrics may be sent through ATHLTH's backend to the AI provider. Off by default. You can revoke either permission at any time.", "Hvis aktivert, kan et minimum av relevant helsekontekst som søvn, HRV, puls og treningsmålinger sendes gjennom ATHLTHs backend til AI-leverandøren. Av som standard. Begge samtykker kan trekkes tilbake når som helst."))
                }
            }
            ATHLTHSettingsGroup(title: tr("Personalization", "Personalisering")) {
                PremiumSettingsCard {
                    consentRow("sparkles", tr("Personalized ATHLTH offers", "Personlige ATHLTH-tilbud"),
                               tr("Based on selected goals and interests", "Basert på valgte mål og interesser"),
                               Binding(get: { session.onboardingProfile?.personalizedOfferConsent == .granted },
                                       set: { session.setPersonalizedOfferConsent($0 ? .granted : .declined) }))
                    detail(tr("Apple Health / HealthKit data is excluded from offer targeting.", "Apple Health-data brukes ikke til målretting av tilbud."))
                }
            }
            ATHLTHSettingsGroup(title: tr("Privacy", "Personvern")) {
                PremiumSettingsCard {
                    detail(tr("These permissions are separate from Apple Health access, private account synchronization and backup. Raw Apple Health values are not automatically attached to shared workouts, routes or plans.", "Disse samtykkene er separate fra Apple Health-tilgang, privat kontosynkronisering og sikkerhetskopi. Rådata fra Apple Health legges ikke automatisk ved delte økter, ruter eller planer."))
                    NavigationLink { LegalDocumentView(kind: .privacy) } label: {
                        PremiumSettingsRow(icon: "lock.shield", title: tr("Privacy policy", "Personvernerklæring")) {
                            Image(systemName: "chevron.right").foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
        .task(id: session.profile.userID) {
            historyConsent = session.signedIn && (AccountLocalStorage.read(Bool.self, name: "coachHistoryConsent", userID: session.profile.userID) ?? false)
        }
    }
    private func consentRow(_ icon: String, _ title: String, _ subtitle: String, _ binding: Binding<Bool>) -> some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep, iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: title, subtitle: subtitle) {
            Toggle(title, isOn: binding).labelsHidden().tint(ATHLTHTheme.premiumGold).fixedSize()
                .disabled(!session.signedIn)
        }
    }
    private func detail(_ value: String) -> some View {
        Text(value).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 14)
    }
}

struct ATHLTHAccountSecurityView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var accountService: SupabaseAccountService

    @State private var signOutInProgress = false
    @State private var sendingReset = false
    @State private var showingEmailChange = false
    @AppStorage(ATHLTHAppLock.preferenceKey) private var appLockOwner = ""
    @State private var changingAppLock = false
    @State private var appLockError: String?
    @State private var statusMessage: String?
    @State private var statusIsError = false

    private func tr(_ english: String, _ norwegian: String) -> String {
        accountText(english: english, norwegian: norwegian)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Account & Security", "Konto og sikkerhet"))
                        .font(.system(size: 32, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(tr("Manage your account, access and private data.", "Administrer kontoen din, tilgang og private data."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }

                accountSection(tr("Account", "Konto")) {
                    PremiumSettingsCard {
                        PremiumSettingsRow(
                            icon: "envelope",
                            iconTint: ATHLTHTheme.accentDeep,
                            iconBackground: ATHLTHTheme.premiumGoldSoft,
                            title: tr("Email", "E-post")
                        ) { EmptyView() }
                        VStack(alignment: .leading, spacing: 7) {
                            Text(accountEmail)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if session.signInMethod == .apple &&
                                accountEmail.lowercased().hasSuffix("@privaterelay.appleid.com") {
                                Label(tr("Apple Hide My Email · forwarding address", "Skjul e-postadressen min · Apple-videresending"), systemImage: "eye.slash")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)

                        if session.signInMethod == .email {
                            SettingsDivider()
                            Button { showingEmailChange = true } label: {
                                accountLinkRow(icon: "envelope.badge.shield.half.filled",
                                               title: tr("Change email", "Endre e-post"),
                                               subtitle: tr("Confirm a new sign-in address", "Bekreft ny innloggingsadresse"))
                            }
                            .buttonStyle(.plain)
                            .disabled(signOutInProgress || sendingReset)
                        }
                        SettingsDivider()
                        accountFact(icon: session.signInMethod == .apple ? "apple.logo" : "key",
                                    title: tr("Sign-in method", "Innloggingsmetode"),
                                    value: signInMethodTitle)
                        SettingsDivider()
                        accountFact(icon: "calendar",
                                    title: tr("Member since", "Medlem siden"),
                                    value: session.accountCreatedAt.formatted(date: .abbreviated, time: .omitted))
                    }
                }

                if session.signInMethod == .email || session.signInMethod == .apple {
                    accountSection(tr("Security", "Sikkerhet")) {
                        PremiumSettingsCard {
                            if session.signInMethod == .email {
                                Button {
                                    Task { await sendPasswordReset() }
                                } label: {
                                    PremiumSettingsRow(
                                        icon: "key.fill",
                                        iconTint: ATHLTHTheme.accentDeep,
                                        iconBackground: ATHLTHTheme.premiumGoldSoft,
                                        title: tr("Change password", "Endre passord"),
                                        subtitle: tr("Receive a secure reset link by email", "Motta en sikker lenke på e-post")
                                    ) {
                                        if sendingReset { ProgressView() }
                                        else { accountChevron }
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(sendingReset || signOutInProgress)
                            } else {
                                PremiumSettingsRow(
                                    icon: "apple.logo",
                                    iconTint: ATHLTHTheme.accentDeep,
                                    iconBackground: ATHLTHTheme.premiumGoldSoft,
                                    title: tr("Sign in with Apple", "Logg på med Apple"),
                                    subtitle: tr("Your Apple account manages authentication", "Apple-kontoen din styrer innloggingen")
                                ) { EmptyView() }
                                Text(tr("Manage Apple sign-in and account security in your Apple account settings.", "Administrer Apple-innlogging og kontosikkerhet i innstillingene for Apple-kontoen din."))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 14)
                            }
                        }
                    }
                }

                accountSection(tr("App lock", "Applås")) {
                    PremiumSettingsCard {
                        PremiumSettingsRow(
                            icon: "faceid",
                            iconTint: ATHLTHTheme.accentDeep,
                            iconBackground: ATHLTHTheme.premiumGoldSoft,
                            title: tr("Face ID / Touch ID", "Face ID / Touch ID"),
                            subtitle: tr("Lock the app when you leave it", "Lås appen når du forlater den")
                        ) {
                            Toggle(tr("App lock", "Applås"), isOn: Binding(
                                get: { appLockOwner == session.profile.userID.uuidString },
                                set: { value in Task { await changeAppLock(value) } }
                            ))
                            .labelsHidden()
                            .tint(ATHLTHTheme.premiumGold)
                            .disabled(changingAppLock || !session.signedIn)
                        }
                    }
                    Text(tr("Applies only to this device. Device passcode is available as a fallback. Workouts continue in the background.", "Gjelder bare denne enheten. Enhetskode kan brukes som reserve. Treningen fortsetter i bakgrunnen."))
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                        .padding(.horizontal, 8)
                    if let appLockError {
                        Text(appLockError).font(.caption).foregroundStyle(.red)
                    }
                }

                accountSection(tr("Sessions", "Innlogginger")) {
                    PremiumSettingsCard {
                        NavigationLink {
                            ATHLTHAccountSessionsView()
                        } label: {
                            accountLinkRow(icon: "iphone.and.arrow.forward",
                                           title: tr("Signed-in devices", "Innloggede enheter"),
                                           subtitle: tr("Manage access and login history", "Administrer tilgang og innloggingshistorikk"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("athlth-account-devices")
                        .disabled(signOutInProgress || sendingReset)
                    }
                }

                accountPrivacySection

                accountSection(tr("Account actions", "Kontohandlinger")) {
                    PremiumSettingsCard {
                        ATHLTHAccountSignOutControl(
                            allDevices: false,
                            inProgress: $signOutInProgress,
                            blocked: sendingReset,
                            onStart: { statusMessage = nil },
                            onError: { error in
                                statusIsError = true
                                statusMessage = error
                            }
                        ) {
                            PremiumSettingsRow(
                                icon: "rectangle.portrait.and.arrow.right",
                                iconTint: ATHLTHTheme.accentDeep,
                                iconBackground: ATHLTHTheme.premiumGoldSoft,
                                title: tr("Sign out", "Logg ut"),
                                subtitle: tr("Keep your account and sign out of this device", "Behold kontoen, men logg ut på denne enheten")
                            ) {
                                if signOutInProgress { ProgressView() }
                                else { accountChevron }
                            }
                        }
                        SettingsDivider()
                        NavigationLink {
                            DeleteAccountView()
                        } label: {
                            PremiumSettingsRow(
                                icon: "trash",
                                iconTint: .red,
                                iconBackground: Color.red.opacity(0.07),
                                title: tr("Delete account", "Slett konto"),
                                subtitle: tr("Permanent and cannot be undone", "Permanent og kan ikke angres"),
                                titleColor: .red
                            ) { accountChevron }
                        }
                        .buttonStyle(.plain)
                        .disabled(signOutInProgress)
                    }
                    Text(tr("Signing out clears account-specific cached data on this device. Account deletion is permanent.", "Utlogging tømmer kontospesifikke hurtigbufferdata på denne enheten. Sletting av kontoen er permanent."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .padding(.horizontal, 8)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("athlth-account-security-scroll")
        .background {
            LinearGradient(colors: [ATHLTHTheme.canvasTop, .white, ATHLTHTheme.canvasBottom],
                           startPoint: .top, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .navigationTitle(
            accountText(
                english: "Account & Security",
                norwegian: "Konto og sikkerhet"
            )
        )
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEmailChange) {
            ATHLTHChangeAccountEmailView()
        }
        .alert(
            statusIsError ? "ATHLTH" : tr("Check Your Email", "Sjekk e-posten din"),
            isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(statusMessage ?? "")
        }
    }

    @MainActor private func changeAppLock(_ enabled: Bool) async {
        guard !changingAppLock, session.signedIn else { return }
        let owner = session.profile.userID
        changingAppLock = true
        appLockError = nil
        defer { changingAppLock = false }
        let accepted = await ATHLTHAppLock.authenticate(reason: tr(
            "Confirm app lock change", "Bekreft endring av applås"))
        guard session.signedIn, owner == session.profile.userID else { return }
        if accepted {
            appLockOwner = enabled ? owner.uuidString : ""
        } else {
            appLockError = tr("Authentication was not completed. The setting is unchanged.", "Autentisering ble ikke fullført. Innstillingen er uendret.")
        }
    }

    private var accountChevron: some View {
        Image(systemName: "chevron.right")
            .foregroundStyle(ATHLTHTheme.mutedText.opacity(0.72))
    }

    private var accountPrivacySection: some View {
                accountSection(tr("Privacy & data", "Personvern og data")) {
                    PremiumSettingsCard {
                        NavigationLink {
                            ATHLTHAccountAIConsentView()
                        } label: {
                            accountLinkRow(icon: "shield.lefthalf.filled", title: tr("AI & data consent", "AI og datasamtykker"),
                                           subtitle: tr("Manage consent and AI access", "Administrer samtykker og AI-tilgang"))
                        }
                        .buttonStyle(.plain)
                        SettingsDivider()
                        NavigationLink {
                            ATHLTHCloudBackupView()
                        } label: {
                            accountLinkRow(icon: "externaldrive.badge.icloud", title: tr("Cloud backup", "Sikkerhetskopiering"),
                                           subtitle: tr("Back up and restore training data", "Sikkerhetskopier og gjenopprett treningsdata"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("athlth-settings-cloud-backup")
                        SettingsDivider()
                        NavigationLink {
                            ATHLTHDataExportView()
                        } label: {
                            accountLinkRow(icon: "square.and.arrow.up", title: tr("Export ATHLTH data", "Eksporter ATHLTH-data"),
                                           subtitle: tr("Request a copy of your data", "Få en kopi av opplysningene dine"))
                        }
                        .buttonStyle(.plain)
                    }
                }

    }

    private func accountSection<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(2.8)
                .foregroundStyle(ATHLTHTheme.accentDeep.opacity(0.82))
                .padding(.leading, 16)
            content()
        }
    }

    private func accountFact(icon: String, title: String, value: String) -> some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep,
                           iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: title, subtitle: value) { EmptyView() }
    }

    private func accountLinkRow(icon: String, title: String, subtitle: String) -> some View {
        PremiumSettingsRow(icon: icon, iconTint: ATHLTHTheme.accentDeep,
                           iconBackground: ATHLTHTheme.premiumGoldSoft,
                           title: title, subtitle: subtitle) { accountChevron }
    }

    private func accountText(
        english: String,
        norwegian: String
    ) -> String {
        ATHLTHLocalization.choose(
            english: english,
            norwegian: norwegian
        )
    }

    private var accountEmail: String {
        if let email = accountService.currentEmail, !email.isEmpty {
            return email
        }

        return session.signInMethod == .apple
            ? accountText(
                english: "Managed by Apple",
                norwegian: "Administreres av Apple"
            )
            : accountText(
                english: "Unavailable",
                norwegian: "Ikke tilgjengelig"
            )
    }

    private var signInMethodTitle: String {
        switch session.signInMethod {
        case .apple:
            return accountText(
                english: "Sign in with Apple",
                norwegian: "Logg på med Apple"
            )
        case .email:
            return accountText(
                english: "Email & password",
                norwegian: "E-post og passord"
            )
        case .none:
            return accountText(
                english: "ATHLTH account",
                norwegian: "ATHLTH-konto"
            )
        }
    }

    private func sendPasswordReset() async {
        guard !sendingReset, !signOutInProgress else { return }
        sendingReset = true
        statusMessage = nil
        defer { sendingReset = false }

        do {
            try await accountService.sendPasswordResetForCurrentAccount()
            statusIsError = false
            statusMessage = ATHLTHLocalization.format(
                english: "We sent a secure password-reset link to %@.",
                norwegian: "Vi sendte en sikker lenke for å tilbakestille passordet til %@.",
                accountEmail
            )
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

}


struct SpotifySettingsView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore

    @State private var showingPlaylistPicker = false
    @State private var showingQuickPlaylistOne = false
    @State private var showingQuickPlaylistTwo = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 44, height: 44)
                        .background(
                            ATHLTHTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Spotify")
                            .font(.headline)
                        Text(spotify.connectionState.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    if spotify.connectionState == .connecting ||
                        spotify.isRefreshingPlaylists {
                        ProgressView()
                            .controlSize(.small)
                    } else if spotify.isConnected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .accessibilityLabel(localized(
                                english: "Connected",
                                norwegian: "Tilkoblet"
                            ))
                    }
                }
            }

            if !spotify.isConfigured {
                Section(localized(
                    english: "Developer setup",
                    norwegian: "Utvikleroppsett"
                )) {
                    Label(
                        localized(
                            english: "Spotify is not configured in this build.",
                            norwegian: "Spotify er ikke konfigurert i denne versjonen."
                        ),
                        systemImage: "wrench.and.screwdriver"
                    )
                    Text(spotify.setupMessage ?? localized(
                        english: "Configure Spotify before connecting an account.",
                        norwegian: "Konfigurer Spotify før du kobler til en konto."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Text("Redirect URI: \(spotify.redirectURIForDiagnostics)")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            } else if spotify.isConnected {
                Section(localized(
                    english: "Playback during workouts",
                    norwegian: "Avspilling under trening"
                )) {
                    Toggle(isOn: $settings.spotifyAutoplayLinkedPlaylists) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(localized(
                                english: "Start music automatically",
                                norwegian: "Start musikk automatisk"
                            ))
                            Text(localized(
                                english: "Play the linked playlist when a workout starts.",
                                norwegian: "Spill av den valgte spillelisten når økten starter."
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .tint(ATHLTHTheme.accentDeep)

                    Button {
                        showingPlaylistPicker = true
                    } label: {
                        HStack(spacing: 12) {
                            playlistArtwork(settings.spotifyDefaultPlaylist)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(localized(
                                    english: "Default playlist",
                                    norwegian: "Standardspilleliste"
                                ))
                                .font(.subheadline)
                                .foregroundStyle(.primary)

                                Text(
                                    settings.spotifyDefaultPlaylist?.name ??
                                    localized(
                                        english: "No playlist selected",
                                        norwegian: "Ingen spilleliste valgt"
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Text(localized(
                        english: "Used for new Quick Train sessions. Planned workouts and training plans can choose their own playlist or keep music off.",
                        norwegian: "Brukes for nye Quick Train-økter. Planlagte økter og treningsplaner kan velge egen spilleliste eller slå av musikk."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if settings.spotifyDefaultPlaylist == nil &&
                        settings.spotifyAutoplayLinkedPlaylists {
                        Label(
                            localized(
                                english: "Quick workouts need a default playlist to start music automatically.",
                                norwegian: "Velg en standardspilleliste for at Quick Train skal starte musikk automatisk."
                            ),
                            systemImage: "info.circle"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Section(localized(
                    english: "Music shortcuts during workouts",
                    norwegian: "Musikksnarveier under trening"
                )) {
                    HStack(spacing: 12) {
                        emojiMenu(index: 1, selection: $settings.spotifyQuickPlaylistOneEmoji)
                        Button { showingQuickPlaylistOne = true } label: {
                            shortcutRow(number: 1, playlist: settings.spotifyQuickPlaylistOne)
                        }
                        .buttonStyle(.plain)
                    }
                    HStack(spacing: 12) {
                        emojiMenu(index: 2, selection: $settings.spotifyQuickPlaylistTwoEmoji)
                        Button { showingQuickPlaylistTwo = true } label: {
                            shortcutRow(number: 2, playlist: settings.spotifyQuickPlaylistTwo)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(localized(
                        english: "Tap an emoji to change the shortcut icon. Tap the playlist name to choose its music.",
                        norwegian: "Trykk på emojien for å endre ikonet. Trykk på spillelisten for å velge musikk."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Text(localized(
                        english: "Tap a shortcut during a workout to switch playlists. Music only starts when you choose it.",
                        norwegian: "Trykk på en snarvei under trening for å bytte spilleliste. Musikken starter bare når du velger snarveien."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Section {
                    DisclosureGroup(localized(
                        english: "Spotify and Apple Watch",
                        norwegian: "Spotify og Apple Watch"
                    )) {
                        Text(localized(
                            english: "Watch-only workouts remain independent of Spotify on iPhone. Spotify never prevents a workout from starting, even if playback is unavailable.",
                            norwegian: "Trening som startes kun på Apple Watch, fungerer uavhengig av Spotify på iPhone. Du kan alltid starte en treningsøkt selv om Spotify er utilgjengelig."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        spotify.disconnect()
                        settings.spotifyConnected = false
                    } label: {
                        Label(
                            localized(
                                english: "Disconnect Spotify",
                                norwegian: "Koble fra Spotify"
                            ),
                            systemImage: "link.badge.minus"
                        )
                    }
                }
            } else {
                Section {
                    Button {
                        spotify.connect()
                    } label: {
                        Label(
                            localized(
                                english: "Connect Spotify",
                                norwegian: "Koble til Spotify"
                            ),
                            systemImage: "link"
                        )
                    }
                    .disabled(spotify.connectionState == .connecting)

                    Text(localized(
                        english: "Connect securely to select playlists and control music during workouts. You can disconnect at any time.",
                        norwegian: "Koble til sikkert for å velge spillelister og styre musikk under trening. Du kan koble fra når som helst."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            if let error = spotify.lastErrorMessage, !error.isEmpty {
                Section(localized(
                    english: "Spotify connection issue",
                    norwegian: "Problem med Spotify-tilkoblingen"
                )) {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)

                    DisclosureGroup(localized(
                        english: "Technical details",
                        norwegian: "Tekniske detaljer"
                    )) {
                        Text("Spotify redirect URI")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(spotify.redirectURIForDiagnostics)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)

                        Text(localized(
                            english: "If Spotify reports an authorization error, this must match the Redirect URI in the Spotify Developer Dashboard.",
                            norwegian: "Ved en autorisasjonsfeil må adressen være lik Redirect URI i Spotify Developer Dashboard."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .athlthBrandedForm()
        .navigationTitle("Spotify")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingPlaylistPicker) {
            SpotifyPlaylistPickerView(
                title: localized(
                    english: "Default Spotify playlist",
                    norwegian: "Standardspilleliste"
                ),
                selection: $settings.spotifyDefaultPlaylist
            )
        }
        .sheet(isPresented: $showingQuickPlaylistOne) {
            SpotifyPlaylistPickerView(
                title: localized(
                    english: "Playlist shortcut 1",
                    norwegian: "Spillelistesnarvei 1"
                ),
                selection: $settings.spotifyQuickPlaylistOne
            )
        }
        .sheet(isPresented: $showingQuickPlaylistTwo) {
            SpotifyPlaylistPickerView(
                title: localized(
                    english: "Playlist shortcut 2",
                    norwegian: "Spillelistesnarvei 2"
                ),
                selection: $settings.spotifyQuickPlaylistTwo
            )
        }
        .task {
            settings.spotifyConnected = spotify.isConnected

            if spotify.isConnected && spotify.playlists.isEmpty {
                await spotify.refreshPlaylists()
            }
        }
        .onChange(of: spotify.connectionState) { _, _ in
            settings.spotifyConnected = spotify.isConnected
        }
    }

    private func emojiMenu(index: Int, selection: Binding<String>) -> some View {
        Menu {
            Picker(localized(english: "Emoji", norwegian: "Emoji"), selection: selection) {
                ForEach(AppSettingsStore.spotifyShortcutEmojiOptions, id: \.self) { emoji in
                    Text(emoji).tag(emoji)
                }
            }
        } label: {
            Text(selection.wrappedValue)
                .font(.system(size: 25))
                .frame(width: 46, height: 46)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
        }
        .accessibilityLabel(localized(english: "Change emoji for playlist \(index)", norwegian: "Endre emoji for spilleliste \(index)"))
        .accessibilityValue(selection.wrappedValue)
    }

    private func shortcutRow(
        number: Int,
        playlist: SpotifyPlaylistReference?
    ) -> some View {
        HStack(spacing: 12) {

            VStack(alignment: .leading, spacing: 3) {
                Text(localized(
                    english: "Playlist \(number)",
                    norwegian: "Spilleliste \(number)"
                ))
                .font(.subheadline)
                .foregroundStyle(.primary)

                Text(playlist?.name ?? localized(
                    english: "No playlist selected",
                    norwegian: "Ingen spilleliste valgt"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func playlistArtwork(_ playlist: SpotifyPlaylistReference?) -> some View {
        if let artworkURL = playlist?.artworkURL {
            ATHLTHStorageImage(url: artworkURL) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    artworkPlaceholder
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
        } else {
            artworkPlaceholder
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
        }
    }

    private var artworkPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(ATHLTHTheme.accentSoft)
            .overlay {
                Image(systemName: "music.note.list")
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
    }

    private func localized(english: String, norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }
}
