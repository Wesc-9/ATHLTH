import AuthenticationServices
import CryptoKit
import Foundation
import Supabase

enum EmailSignUpOutcome {
    case confirmationRequired
    case authenticated(BackendUserBootstrap)
}

@MainActor
final class SupabaseAccountService: ObservableObject {
    static let emailConfirmationURL = URL(string: "athlth://auth/confirm")!
    static let passwordResetURL = URL(string: "athlth://auth/reset")!

    @Published private(set) var passwordRecoveryPending = false

    private let client: SupabaseClient
    private var appleRawNonce: String?
    private var workoutSetupSyncOwners = Set<UUID>()

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    var currentUserID: UUID? {
        client.auth.currentUser?.id
    }

    var currentEmail: String? {
        client.auth.currentUser?.email
    }

    var hasPersistedSession: Bool {
        client.auth.currentSession != nil
    }

    func prepareAppleSignIn(_ request: ASAuthorizationAppleIDRequest) {
        let rawNonce = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        appleRawNonce = rawNonce
        request.requestedScopes = [.email, .fullName]
        request.nonce = Self.sha256(rawNonce)
    }

    func signInWithApple(
        credential: ASAuthorizationAppleIDCredential
    ) async throws -> BackendUserBootstrap {
        guard let rawNonce = appleRawNonce else {
            throw SupabaseAccountError.missingAppleNonce
        }

        await clearSessionBeforeInteractiveAuthenticationIfNeeded()

        guard appleRawNonce == rawNonce else {
            throw SupabaseAccountError.missingAppleNonce
        }

        defer { appleRawNonce = nil }

        guard let idToken = credential.identityToken
            .flatMap({ String(data: $0, encoding: .utf8) })
        else {
            throw SupabaseAccountError.missingAppleIDToken
        }

        do {
            _ = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(
                    provider: .apple,
                    idToken: idToken,
                    nonce: rawNonce
                )
            )
        } catch {
            throw SupabaseAccountError.appleSignInFailed(
                Self.appleSignInMessage(for: error)
            )
        }

        if let authorizationCode = credential.authorizationCode
            .flatMap({ String(data: $0, encoding: .utf8) }),
           !authorizationCode.isEmpty {
            // Apple authorization codes are short-lived and single-use.
            // Exchange them server-side immediately so ATHLTH can revoke
            // Sign in with Apple authorization if the account is deleted.
            _ = try? await registerAppleAuthorizationCode(authorizationCode)
        }

        if let fullName = credential.fullName {
            let givenName = fullName.givenName?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let middleName = fullName.middleName?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let familyName = fullName.familyName?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let displayName = [givenName, middleName, familyName]
                .filter { !$0.isEmpty }
                .joined(separator: " ")

            if !displayName.isEmpty {
                _ = try? await client.auth.update(
                    user: UserAttributes(
                        data: [
                            "full_name": .string(displayName),
                            "given_name": .string(givenName),
                            "family_name": .string(familyName)
                        ]
                    )
                )

                if let userID = currentUserID {
                    _ = try? await client
                        .from("profiles")
                        .update(["display_name": displayName])
                        .eq("id", value: userID)
                        .execute()
                }
            }
        }

        return try await loadCurrentUser()
    }

    func signUp(
        email: String,
        password: String,
        firstName: String,
        lastName: String
    ) async throws -> EmailSignUpOutcome {
        await clearSessionBeforeInteractiveAuthenticationIfNeeded()

        let cleanFirstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLastName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullName = [cleanFirstName, cleanLastName]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let response = try await client.auth.signUp(
            email: email,
            password: password,
            data: [
                "full_name": .string(fullName),
                "given_name": .string(cleanFirstName),
                "family_name": .string(cleanLastName)
            ],
            redirectTo: Self.emailConfirmationURL
        )

        if response.session != nil {
            return .authenticated(try await loadCurrentUser())
        }

        return .confirmationRequired
    }

    func signIn(email: String, password: String) async throws -> BackendUserBootstrap {
        await clearSessionBeforeInteractiveAuthenticationIfNeeded()

        try await client.auth.signIn(
            email: email,
            password: password
        )
        return try await loadCurrentUser()
    }

    func sendPasswordReset(email: String) async throws {
        try await client.auth.resetPasswordForEmail(
            email,
            redirectTo: Self.passwordResetURL
        )
    }

    // Use the Auth provider's confirmation workflow; never update auth.users directly.
    func requestEmailChange(_ email: String) async throws {
        guard let current = client.auth.currentUser,
              current.appMetadata["provider"]?.stringValue == "email",
              current.email?.caseInsensitiveCompare(email) != .orderedSame else {
            throw SupabaseAccountError.emailUnavailable
        }
        try await client.auth.update(
            user: UserAttributes(email: email),
            redirectTo: Self.emailConfirmationURL
        )
        objectWillChange.send()
    }

    func refreshAccountEmail() async throws {
        _ = try await client.auth.refreshSession()
        objectWillChange.send()
    }

    func updateRecoveredPassword(_ newPassword: String) async throws -> BackendUserBootstrap {
        try await client.auth.update(
            user: UserAttributes(password: newPassword)
        )
        passwordRecoveryPending = false
        return try await loadCurrentUser()
    }

    func handleAuthCallback(_ url: URL) async throws -> BackendUserBootstrap? {
        guard url.scheme?.lowercased() == "athlth",
              url.host?.lowercased() == "auth"
        else {
            return nil
        }

        _ = try await client.auth.session(from: url)

        if url.path == "/reset" {
            passwordRecoveryPending = true
            return nil
        }

        if url.path == "/confirm" {
            return try await loadCurrentUser()
        }

        return nil
    }

    func cancelPasswordRecovery() {
        passwordRecoveryPending = false
    }

    func signOut(allDevices: Bool = false) async throws {
        await APNsPushManager.shared.unregisterCurrentDevice()
        try await client.auth.signOut(scope: allDevices ? .global : .local)
        passwordRecoveryPending = false
    }

    func accountSessions(deviceKind: String) async throws -> [ATHLTHAccountSession] {
        struct Params: Encodable { let p_device_kind: String }
        return try await client.rpc("athlth_my_account_sessions", params: Params(p_device_kind: deviceKind))
            .execute().value
    }

    func revokeAccountSession(_ id: UUID) async throws -> Bool {
        struct Params: Encodable { let p_session_id: UUID }
        return try await client.rpc("athlth_revoke_my_other_session", params: Params(p_session_id: id))
            .execute().value
    }


    /// Clears a Supabase session that survived an app reinstall in Keychain.
    /// This is intentionally local-only so a fresh install on this iPhone
    /// does not sign the user out of ATHLTH on their other devices.
    func discardUnexpectedPersistedSession() async {
        await clearSessionBeforeInteractiveAuthenticationIfNeeded()
        appleRawNonce = nil
    }

    private func clearSessionBeforeInteractiveAuthenticationIfNeeded() async {
        guard hasPersistedSession else { return }

        do {
            try await client.auth.signOut(scope: .local)
        } catch {
            // A stale Keychain session must never become authoritative again.
            // Interactive sign-in can still replace it with a new valid session.
        }

        passwordRecoveryPending = false
    }

    func deleteAccount() async throws -> AccountDeletionResult {
        guard currentUserID != nil else {
            throw SupabaseAccountError.notAuthenticated
        }

        let response: DeleteAccountResponse = try await client.functions.invoke(
            "delete-account",
            options: FunctionInvokeOptions(
                body: ["confirm": true]
            )
        )

        guard response.deleted else {
            throw SupabaseAccountError.accountDeletionFailed
        }

        try? await client.auth.signOut()
        passwordRecoveryPending = false

        return AccountDeletionResult(
            appleAuthorizationRevoked: response.appleRevoked,
            appleManualRevocationRequired: response.appleManualRevokeRequired
        )
    }

    private func registerAppleAuthorizationCode(
        _ authorizationCode: String
    ) async throws -> Bool {
        let response: AppleAuthorizationRegistrationResponse =
            try await client.functions.invoke(
                "register-apple-authorization",
                options: FunctionInvokeOptions(
                    body: ["authorization_code": authorizationCode]
                )
            )

        return response.registered
    }

    func restoreCurrentUser() async throws -> BackendUserBootstrap? {
        guard hasPersistedSession else { return nil }

        // Force Supabase to validate/refresh the stored session before
        // trusting locally persisted ATHLTH sign-in state.
        _ = try await client.auth.session

        guard currentUserID != nil else { return nil }
        return try await loadCurrentUser()
    }

    /// Private, user-editable preference, never used for authorization.
    /// A timestamped account-local copy survives offline edits and retries.
    func syncWorkoutSetup(session: AppSessionStore, settings: AppSettingsStore) async {
        let owner = session.profile.userID
        guard session.signedIn, !session.previewModeEnabled, currentUserID == owner,
              !workoutSetupSyncOwners.contains(owner) else { return }
        workoutSetupSyncOwners.insert(owner)
        defer { workoutSetupSyncOwners.remove(owner) }

        func sameAccount() -> Bool {
            !Task.isCancelled && session.signedIn && !session.previewModeEnabled &&
            session.profile.userID == owner && currentUserID == owner
        }
        let key = "athlth_workout_setup_v1"
        do {
            let user = try await client.auth.user()
            guard sameAccount(), user.id == owner else { return }
            let remote: ATHLTHWorkoutSetupAccountRecord?
            if case let .string(value)? = user.userMetadata[key] {
                remote = try JSONDecoder().decode(ATHLTHWorkoutSetupAccountRecord.self, from: Data(value.utf8))
                guard remote?.valid == true else { return }
            } else {
                remote = nil
            }
            let local = settings.accountWorkoutSetupRecord(ownerID: owner)
            if let local, local.valid, remote == nil || local.editedAt > (remote?.editedAt ?? 0) {
                let bytes = try JSONEncoder().encode(local)
                guard sameAccount(), let value = String(data: bytes, encoding: .utf8) else { return }
                _ = try await client.auth.update(user: UserAttributes(data: [key: .string(value)]))
            } else if let remote, remote != local {
                guard sameAccount() else { return }
                settings.applyAccountWorkoutSetup(remote, ownerID: owner)
            }
        } catch {
            // Keep the account-local choice; retry on foreground/network restore.
        }
    }

    func currentUserNameSeed() async -> String? {
        guard let user = try? await client.auth.user() else {
            return nil
        }

        for key in ["given_name", "first_name", "full_name", "name"] {
            guard case let .string(value)? = user.userMetadata[key] else {
                continue
            }

            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                return clean
            }
        }

        return nil
    }

    func loadCurrentUser() async throws -> BackendUserBootstrap {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        async let profile: BackendProfile = client
            .from("profiles")
            .select()
            .eq("id", value: userID)
            .single()
            .execute()
            .value

        async let role: BackendAccountRole = client
            .from("account_roles")
            .select()
            .eq("user_id", value: userID)
            .single()
            .execute()
            .value

        async let entitlement: BackendSubscriptionEntitlement = client
            .from("subscription_entitlements")
            .select()
            .eq("user_id", value: userID)
            .single()
            .execute()
            .value

        // Optional owner/admin Plus grants do not overwrite App Store proof.
        // If the grants migration is unavailable, authentication still works.
        let grantRows: [BackendAdminPlusGrant]? = try? await client
            .from("athlth_admin_plus_grants")
            .select("expires_at,revoked_at")
            .eq("user_id", value: userID)
            .limit(1)
            .execute()
            .value

        return try await BackendUserBootstrap(
            profile: profile,
            role: role,
            entitlement: entitlement,
            adminPlusGrant: grantRows?.first
        )
    }

    func markOnboardingComplete() async throws {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        try await client
            .from("profiles")
            .update([
                "onboarding_completed": "true",
                "onboarding_completed_at": ISO8601DateFormatter().string(from: Date())
            ])
            .eq("id", value: userID)
            .execute()
    }

    func claimUsername(_ username: String) async throws {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        let cleaned = Self.cleanedUsername(username)

        try await client
            .from("profiles")
            .update(["username": cleaned])
            .eq("id", value: userID)
            .execute()
    }

    func isUsernameAvailable(_ username: String) async throws -> Bool {
        guard currentUserID != nil else {
            throw SupabaseAccountError.notAuthenticated
        }

        let cleaned = Self.cleanedUsername(username)
        guard cleaned.count >= 3 else { return false }

        let available: Bool = try await client
            .rpc(
                "is_username_available",
                params: UsernameAvailabilityParams(candidate: cleaned)
            )
            .execute()
            .value

        return available
    }

    func updateProfile(
        displayName: String,
        username: String,
        bio: String,
        avatarURL: URL?
    ) async throws -> BackendUserBootstrap {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        let cleanName = displayName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUsername = Self.cleanedUsername(username)
        let cleanBio = bio
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanName.isEmpty else {
            throw SupabaseAccountError.invalidProfile(ATHLTHLocalization.choose(english: "Display name cannot be empty.", norwegian: "Visningsnavnet kan ikke være tomt."))
        }

        guard UsernameGenerator.isValid(cleanUsername) else {
            throw SupabaseAccountError.invalidProfile(
                ATHLTHLocalization.choose(english: "Username must be 3–20 characters and use only a–z, 0–9 and underscore.", norwegian: "Brukernavnet må ha 3–20 tegn og kan bare inneholde a–z, 0–9 og understrek.")
            )
        }

        guard cleanBio.count <= 160 else {
            throw SupabaseAccountError.invalidProfile(ATHLTHLocalization.choose(english: "Bio can be up to 160 characters.", norwegian: "Bio kan ha opptil 160 tegn."))
        }

        let update = ProfileUpdate(
            username: cleanUsername,
            displayName: cleanName,
            bio: cleanBio,
            avatarURL: avatarURL?.absoluteString
        )

        try await client
            .from("profiles")
            .update(update)
            .eq("id", value: userID)
            .execute()

        guard currentUserID == userID, !Task.isCancelled else { throw CancellationError() }
        _ = try? await client.auth.update(
            user: UserAttributes(
                data: ["full_name": .string(cleanName)]
            )
        )

        guard currentUserID == userID, !Task.isCancelled else { throw CancellationError() }
        let bootstrap = try await loadCurrentUser()
        guard currentUserID == userID, bootstrap.profile.id == userID, !Task.isCancelled else { throw CancellationError() }
        return bootstrap
    }

    func uploadProfileAvatar(
        jpegData: Data
    ) async throws -> URL {
        guard currentUserID != nil else {
            throw SupabaseAccountError.notAuthenticated
        }

        return try await ATHLTHPublicImagePublisher
            .publish(
                jpegData: jpegData,
                purpose: .profileAvatar,
                client: client
            )
            .url
    }

    func uploadProfileHeader(
        jpegData: Data
    ) async throws -> URL {
        guard currentUserID != nil else {
            throw SupabaseAccountError.notAuthenticated
        }

        return try await ATHLTHPublicImagePublisher
            .publish(
                jpegData: jpegData,
                purpose: .profileHeader,
                client: client
            )
            .url
    }

    func updateProfileHeader(
        artworkName: String?,
        imageURL: URL?
    ) async throws -> BackendUserBootstrap {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        let cleanArtwork =
            artworkName?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        try await client
            .from("profiles")
            .update(
                ProfileHeaderUpdate(
                    headerArtworkName:
                        cleanArtwork?.isEmpty == false
                            ? cleanArtwork
                            : nil,
                    headerImageURL:
                        imageURL?.absoluteString
                )
            )
            .eq("id", value: userID)
            .execute()

        guard currentUserID == userID, !Task.isCancelled else { throw CancellationError() }
        let bootstrap = try await loadCurrentUser()
        guard currentUserID == userID, bootstrap.profile.id == userID, !Task.isCancelled else { throw CancellationError() }
        return bootstrap
    }

    func updateProfileHeaderDimStrength(
        _ strength: Double
    ) async throws -> BackendUserBootstrap {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        let clamped =
            min(max(strength, 0), 0.45)

        try await client
            .from("profiles")
            .update(
                ProfileHeaderAppearanceUpdate(
                    headerDimStrength:
                        clamped
                )
            )
            .eq("id", value: userID)
            .execute()

        guard currentUserID == userID, !Task.isCancelled else { throw CancellationError() }
        let bootstrap = try await loadCurrentUser()
        guard currentUserID == userID, bootstrap.profile.id == userID, !Task.isCancelled else { throw CancellationError() }
        return bootstrap
    }

    func removeProfileHeaderImage() async throws -> BackendUserBootstrap {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        try? await client.storage
            .from("profile-avatars")
            .remove(
                paths: [
                    "\(userID.uuidString.lowercased())/header.jpg"
                ]
            )

        return try await updateProfileHeader(
            artworkName: "ProfileHero",
            imageURL: nil
        )
    }

    func removeProfileAvatar() async throws -> BackendUserBootstrap {
        guard let userID = currentUserID else {
            throw SupabaseAccountError.notAuthenticated
        }

        let current = try await loadCurrentUser()
        let path = "\(userID.uuidString.lowercased())/avatar.jpg"

        try await client.storage
            .from("profile-avatars")
            .remove(paths: [path])

        return try await updateProfile(
            displayName: current.profile.displayName ?? "",
            username: current.profile.username ?? "",
            bio: current.profile.bio ?? "",
            avatarURL: nil
        )
    }

    func sendPasswordResetForCurrentAccount() async throws {
        guard let email = currentEmail, !email.isEmpty else {
            throw SupabaseAccountError.emailUnavailable
        }

        try await sendPasswordReset(email: email)
    }

    private static func cleanedUsername(_ username: String) -> String {
        username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func appleSignInMessage(for error: Error) -> String {
        let technicalMessage = error.localizedDescription
        let lowered = technicalMessage.lowercased()

        if lowered.contains("audience") ||
            lowered.contains("client id") ||
            lowered.contains("client_id") {
            return ATHLTHLocalization.choose(english: "Apple sign-in is not configured for this ATHLTH app identifier.", norwegian: "Apple-innlogging er ikke satt opp for denne versjonen av ATHLTH.")
        }

        if lowered.contains("nonce") {
            return ATHLTHLocalization.choose(english: "Apple sign-in verification failed. Please try again.", norwegian: "Apple-innloggingen kunne ikke bekreftes. Prøv igjen.")
        }

        if lowered.contains("provider") {
            return ATHLTHLocalization.choose(english: "Apple sign-in is not fully configured on ATHLTH’s authentication service.", norwegian: "Apple-innlogging er ikke ferdig satt opp i innloggingstjenesten til ATHLTH.")
        }

        return ATHLTHLocalization.choose(english: "Apple sign-in failed: \(technicalMessage)", norwegian: "Apple-innloggingen mislyktes: \(technicalMessage)")
    }

}

struct AccountDeletionResult: Equatable {
    let appleAuthorizationRevoked: Bool
    let appleManualRevocationRequired: Bool
}

private struct AppleAuthorizationRegistrationResponse: Decodable {
    let registered: Bool
}

private struct DeleteAccountResponse: Decodable {
    let deleted: Bool
    let appleRevoked: Bool
    let appleManualRevokeRequired: Bool

    enum CodingKeys: String, CodingKey {
        case deleted
        case appleRevoked = "apple_revoked"
        case appleManualRevokeRequired = "apple_manual_revoke_required"
    }
}

private struct UsernameAvailabilityParams: Encodable {
    let candidate: String
}

private struct ProfileHeaderAppearanceUpdate:
    Encodable
{
    let headerDimStrength: Double

    enum CodingKeys:
        String,
        CodingKey
    {
        case headerDimStrength =
            "header_dim_strength"
    }
}

private struct ProfileHeaderUpdate: Encodable {
    let headerArtworkName: String?
    let headerImageURL: String?

    enum CodingKeys: String, CodingKey {
        case headerArtworkName = "header_artwork_name"
        case headerImageURL = "header_image_url"
    }

    func encode(
        to encoder: Encoder
    ) throws {
        var container =
            encoder.container(
                keyedBy: CodingKeys.self
            )

        if let headerArtworkName {
            try container.encode(
                headerArtworkName,
                forKey:
                    .headerArtworkName
            )
        } else {
            try container.encodeNil(
                forKey:
                    .headerArtworkName
            )
        }

        if let headerImageURL {
            try container.encode(
                headerImageURL,
                forKey:
                    .headerImageURL
            )
        } else {
            try container.encodeNil(
                forKey:
                    .headerImageURL
            )
        }
    }
}

private struct ProfileUpdate: Encodable {
    let username: String
    let displayName: String
    let bio: String
    let avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case username
        case displayName = "display_name"
        case bio
        case avatarURL = "avatar_url"
    }
}

enum SupabaseAccountError: LocalizedError {
    case notAuthenticated
    case missingAppleNonce
    case missingAppleIDToken
    case invalidAppleCredential
    case accountDeletionFailed
    case invalidProfile(String)
    case emailUnavailable
    case appleSignInFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return ATHLTHLocalization.choose(english: "No authenticated ATHLTH user is available.", norwegian: "Du er ikke logget inn i ATHLTH.")
        case .missingAppleNonce:
            return ATHLTHLocalization.choose(english: "Apple sign-in could not be securely validated. Please try again.", norwegian: "Apple-innloggingen kunne ikke bekreftes på en trygg måte. Prøv igjen.")
        case .missingAppleIDToken:
            return ATHLTHLocalization.choose(english: "Apple did not return a valid sign-in token.", norwegian: "Apple sendte ikke en gyldig innlogging tilbake.")
        case .invalidAppleCredential:
            return ATHLTHLocalization.choose(english: "Apple returned an invalid sign-in credential.", norwegian: "Apple sendte en ugyldig innlogging tilbake.")
        case .accountDeletionFailed:
            return ATHLTHLocalization.choose(english: "ATHLTH could not confirm that your account was deleted. Please try again.", norwegian: "ATHLTH kunne ikke bekrefte at kontoen din ble slettet. Prøv igjen.")
        case .invalidProfile(let message):
            return message
        case .emailUnavailable:
            return ATHLTHLocalization.choose(english: "No email address is available for this account.", norwegian: "Det finnes ingen e-postadresse for denne kontoen.")
        case .appleSignInFailed(let message):
            return message
        }
    }
}
