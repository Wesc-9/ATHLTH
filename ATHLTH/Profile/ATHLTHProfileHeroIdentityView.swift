import SwiftUI
import Supabase

/// Shared identity layout for the owner and every visited profile. Optional
/// metadata participates in the same centered block instead of reserving
/// individual empty rows; the avatar and statistics stay in a stable band.
struct ATHLTHProfileHeroIdentityView: View {
    let name: String
    let username: String
    let trainingFocus: String?
    let bio: String?
    /// Shown to visitors who are not friends yet.
    var memberSince: String? = nil
    var profileUserID: UUID? = nil
    var nameTrailingInset: CGFloat = 0

    static let avatarHeight: CGFloat = 84
    static let reservedHeight: CGFloat = 135
    static let ownHeroHeight: CGFloat = 236 + (reservedHeight - 108)
    /// Covers the sheet's rounded corners, so the page never shows through them.
    static let sheetOverlap: CGFloat = 30
    /// Every profile has the same header height. The name keeps clear of the
    /// buttons at the top right instead of pushing the header down.
    static let visitedHeroHeight = ownHeroHeight
    static let toolbarNameInset: CGFloat = 72

    private var visibleFocus: String? {
        Self.visibleMetadata(trainingFocus)
    }

    private var visibleBio: String? {
        Self.visibleMetadata(bio)
    }

    nonisolated static func visibleMetadata(_ value: String?) -> String? {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.76)
                    .layoutPriority(1)
                    .padding(.trailing, nameTrailingInset)

                if !username.isEmpty {
                    HStack(spacing: 7) {
                        Text(username)
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        ATHLTHPTProfileBadgeView(profileUserID: profileUserID)
                    }
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                }
            }

            if visibleFocus != nil || visibleBio != nil || memberSince != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if let visibleFocus {
                        Text(visibleFocus)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.96))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if let visibleBio {
                        Text(visibleBio)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.94))
                            .lineLimit(memberSince == nil ? 2 : 1)
                            .truncationMode(.tail)
                    }
                    if let memberSince {
                        Text(memberSince)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.reservedHeight, alignment: .center)
        .shadow(color: .black.opacity(0.52), radius: 2.5, x: 0, y: 1)
        .accessibilityElement(children: .combine)
    }
}

/// Full-bleed photographic shading (no localized background or box behind
/// text). Matching the same gradient in all profile contexts keeps the
/// artwork visible at the top and provides a readable identity and stats.
struct ATHLTHProfileHeroContrast: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.04), location: 0),
                .init(color: .black.opacity(0.13), location: 0.24),
                .init(color: .black.opacity(0.44), location: 0.51),
                .init(color: .black.opacity(0.60), location: 0.76),
                .init(color: .black.opacity(0.72), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


enum ATHLTHPTDate {
    static func string(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

struct ATHLTHPTApplicationRecord: Decodable, Identifiable {
    let id: UUID
    let user_id: UUID
    let legal_name: String
    let issuer: String
    let qualification: String
    let country: String
    let credential_reference: String
    let qualification_date: String
    let status: String
    let valid_until: String?
    var statusTitle: String {
        switch status {
        case "pending": return ATHLTHLocalization.choose(english: "Under review", norwegian: "Til vurdering")
        case "needs_information": return ATHLTHLocalization.choose(english: "More information needed", norwegian: "Mer informasjon kreves")
        case "approved": return ATHLTHLocalization.choose(english: "Approved", norwegian: "Godkjent")
        case "rejected": return ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått")
        case "revoked": return ATHLTHLocalization.choose(english: "Revoked", norwegian: "Trukket tilbake")
        default: return ATHLTHLocalization.choose(english: "Unknown status", norwegian: "Ukjent status")
        }
    }
}

struct ATHLTHPTApplicationView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var application: ATHLTHPTApplicationRecord?
    @State private var name = ""
    @State private var issuer = ""
    @State private var qualification = ""
    @State private var country = ""
    @State private var reference = ""
    @State private var date = Date()
    @State private var adult = false
    @State private var conduct = false
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    private struct Submission: Encodable {
        let user_id: UUID
        let legal_name: String
        let issuer: String
        let qualification: String
        let country: String
        let credential_reference: String
        let qualification_date: String
        let age_confirmed: Bool
        let conduct_confirmed: Bool
    }
    private var canApply: Bool {
        application == nil || ["rejected","revoked"].contains(application?.status ?? "")
    }
    private var complete: Bool {
        [name,issuer,qualification,country].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 } &&
        reference.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 && adult && conduct
    }
    var body: some View {
        Form {
            Section {
                Text("Bli verifisert personlig trener i ATHLTH").font(.headline)
                Text("Vi kontrollerer identitet og kvalifikasjoner direkte hos utsteder eller et uavhengig register. Et sertifikat alene er ikke nok. Søknaden er kun synlig for deg og autoriserte administratorer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if loading { ProgressView() }
            if let application {
                Section("Din søknad") {
                    LabeledContent("Status", value: application.statusTitle)
                    if let until = application.valid_until { LabeledContent("Gyldig til", value: until) }
                }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            if !loading && canApply {
                Section("Kvalifikasjon") {
                    TextField("Fullt navn slik det står hos utsteder", text: $name)
                    TextField("Utdanningssted / sertifiseringsorgan", text: $issuer)
                    TextField("Utdanning og nivå", text: $qualification)
                    TextField("Utstederland", text: $country)
                    TextField("Verifiseringsreferanse eller registerlenke", text: $reference, axis: .vertical)
                    DatePicker("Fullført / utstedt", selection: $date, in: ...Date(), displayedComponents: .date)
                    Text("Ikke oppgi fødselsnummer, passnummer eller last opp legitimasjon i vanlige meldinger.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Bekreftelser") {
                    Toggle("Jeg er minst 18 år", isOn: $adult)
                    Toggle("Jeg bekrefter at opplysningene er korrekte og vil følge ATHLTHs etiske og sikkerhetsmessige regler", isOn: $conduct)
                }
                Button("Send søknad") { Task { await submit() } }
                    .disabled(!complete || busy || !session.signedIn)
            }
        }
        .navigationTitle("Søk om PT-status")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.profile.userID) { await load() }
        .refreshable { await load() }
    }
    @MainActor private func load() async {
        let owner = session.profile.userID
        application = nil; loading = true
        defer { loading = false }
        guard session.signedIn else { return }
        do {
            let rows: [ATHLTHPTApplicationRecord] = try await SupabaseEnvironment.client.from("athlth_pt_applications")
                .select("id,user_id,legal_name,issuer,qualification,country,credential_reference,qualification_date,status,valid_until")
                .eq("user_id", value: owner.uuidString).order("created_at", ascending: false).limit(1).execute().value
            guard owner == session.profile.userID, !Task.isCancelled else { return }
            application = rows.first; error = nil
        } catch { if owner == session.profile.userID { self.error = error.localizedDescription } }
    }
    @MainActor private func submit() async {
        guard complete, canApply, !busy, session.signedIn else { return }
        let owner = session.profile.userID
        busy = true
        defer { busy = false }
        do {
            try await SupabaseEnvironment.client.from("athlth_pt_applications")
                .insert(Submission(user_id: owner, legal_name: String(name.prefix(150)), issuer: String(issuer.prefix(200)),
                    qualification: String(qualification.prefix(200)), country: String(country.prefix(100)),
                    credential_reference: String(reference.prefix(500)), qualification_date: ATHLTHPTDate.string(date),
                    age_confirmed: adult, conduct_confirmed: conduct)).execute()
            guard owner == session.profile.userID else { return }
            await load()
        } catch { if owner == session.profile.userID { self.error = error.localizedDescription } }
    }
}

/// No applicant-supplied profile text or client-controlled flag can create a
/// badge. PT ratings are separate from ratings of downloadable training content.
private struct ATHLTHPTProfileBadgeView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    let profileUserID: UUID?
    @State private var badge: Badge?
    @State private var eligible = false
    @State private var showingRating = false
    @State private var stars = 0
    @State private var saving = false
    @State private var ratingError: String?
    private struct Badge: Decodable {
        let verified: Bool
        let rating_count: Int
        let average_rating: Double?
    }
    private struct Params: Encodable { let p_user: UUID }
    private struct Eligible: Decodable { let trainer_id: UUID }
    private struct ExistingRating: Decodable { let stars: Int }
    private struct RatingWrite: Encodable { let p_trainer: UUID; let p_stars: Int }
    private var target: UUID { profileUserID ?? session.profile.userID }
    var body: some View {
        Group {
            if let badge, badge.verified, !social.isMarketplaceCreatorBlocked(target) {
                HStack(spacing: 5) {
                    Label("PT", systemImage: "checkmark.seal.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(red: 0.92, green: 0.78, blue: 0.48))
                    Button {
                        if eligible { showingRating = true }
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: badge.rating_count > 0 ? "star.fill" : "star")
                            Text(badge.average_rating.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—")
                            if badge.rating_count > 0 { Text("(\(badge.rating_count))") }
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.88))
                    }
                    .buttonStyle(.plain)
                    .disabled(!eligible)
                    .accessibilityLabel(badge.rating_count == 0 ? ATHLTHLocalization.choose(english: "No PT ratings yet", norwegian: "Ingen PT-vurderinger ennå") : ATHLTHLocalization.choose(english: "\(badge.rating_count) PT ratings", norwegian: "\(badge.rating_count) PT-vurderinger"))
                }
                .fixedSize()
                .accessibilityLabel("Verifisert personlig trener")
            }
        }
        .task(id: "\(session.profile.userID)|\(target)") { await load() }
        .sheet(isPresented: $showingRating) {
            VStack(spacing: 20) {
                Text("Vurder personlig trener").font(.headline)
                HStack(spacing: 12) {
                    ForEach(1...5, id: \.self) { star in
                        Button { stars = star } label: {
                            Image(systemName: stars >= star ? "star.fill" : "star")
                                .font(.title2).foregroundStyle(ATHLTHTheme.premiumGold)
                                .frame(minWidth: 40, minHeight: 44)
                        }.buttonStyle(.plain)
                    }
                }
                if let ratingError { Text(ratingError).font(.caption).foregroundStyle(.secondary) }
                Button("Lagre vurdering") { Task { await rate() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(stars == 0 || saving || !eligible)
            }
            .padding(24)
            .presentationDetents([.medium])
        }
    }
    @MainActor private func load() async {
        let owner = session.profile.userID, trainer = target
        badge = nil; eligible = false; stars = 0
        guard session.signedIn, !social.isMarketplaceCreatorBlocked(trainer) else { return }
        do {
            let rows: [Badge] = try await SupabaseEnvironment.client.rpc("athlth_pt_badge", params: Params(p_user: trainer)).execute().value
            guard owner == session.profile.userID, trainer == target, !Task.isCancelled else { return }
            badge = rows.first
            if badge != nil && trainer != owner {
                let clients: [Eligible] = try await SupabaseEnvironment.client.from("athlth_pt_client_eligibility")
                    .select("trainer_id").eq("trainer_id", value: trainer.uuidString).eq("client_id", value: owner.uuidString)
                    .limit(1).execute().value
                guard owner == session.profile.userID, trainer == target, !Task.isCancelled else { return }
                eligible = !clients.isEmpty
                if eligible {
                    let ratings: [ExistingRating] = try await SupabaseEnvironment.client.from("athlth_pt_ratings")
                        .select("stars").eq("trainer_id", value: trainer.uuidString).eq("client_id", value: owner.uuidString)
                        .limit(1).execute().value
                    guard owner == session.profile.userID, trainer == target, !Task.isCancelled else { return }
                    stars = ratings.first?.stars ?? 0
                }
            }
        } catch { }
    }
    @MainActor private func rate() async {
        let owner = session.profile.userID, trainer = target
        guard eligible, !saving, (1...5).contains(stars), trainer != owner else { return }
        saving = true
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("record_athlth_pt_rating",
                params: RatingWrite(p_trainer: trainer, p_stars: stars)).execute()
            guard owner == session.profile.userID, trainer == target else { return }
            showingRating = false
            await load()
        } catch { ratingError = ATHLTHLocalization.choose(english: "Couldn't save the rating.", norwegian: "Kunne ikke lagre vurderingen.") }
    }
}
