import SwiftUI

struct EmailAuthView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: SupabaseAccountService
    @EnvironmentObject private var session: AppSessionStore

    let onAuthenticated: (BackendUserBootstrap, String?) -> Void

    @State private var mode: EmailAuthMode = .signIn
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var acceptedLegal = false
    @State private var showingReset = false
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @State private var confirmationSent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if confirmationSent {
                        confirmationState
                    } else {
                        authForm
                    }
                }
                .padding(24)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(OnboardingBackground().ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !confirmationSent {
                    persistentSubmitBar
                }
            }
            .foregroundStyle(OnboardingTheme.primaryText)
            .preferredColorScheme(.light)
            .navigationTitle("Email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingReset) {
                PasswordResetRequestView(initialEmail: email)
                    .environmentObject(accountService)
            }
            .onChange(of: mode) {
                errorMessage = nil
                firstName = ""
                lastName = ""
                password = ""
                confirmPassword = ""
                acceptedLegal = false
                confirmationSent = false
            }
            .onChange(of: session.signedIn) {
                if session.signedIn {
                    dismiss()
                }
            }
            .onChange(of: accountService.passwordRecoveryPending) {
                if accountService.passwordRecoveryPending {
                    showingReset = false
                    dismiss()
                }
            }
        }
    }

    private var authForm: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Image(systemName: "envelope.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(OnboardingTheme.accent)

                Text(mode == .signIn ? "Welcome back" : "Create your ATHLTH account")
                    .font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)

                Text(
                    mode == .signIn
                        ? ATHLTHLocalization.choose(english: "Sign in with your email and password.", norwegian: "Logg inn med e-post og passord.")
                        : ATHLTHLocalization.choose(english: "Create an account, then verify your email before continuing.", norwegian: "Opprett en konto og bekreft e-posten din før du fortsetter.")
                )
                .foregroundStyle(OnboardingTheme.mutedText)
                .multilineTextAlignment(.center)
            }

            Picker("Email account", selection: $mode) {
                ForEach(EmailAuthMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)

            OnboardingCard {
                VStack(spacing: 14) {
                    if mode == .createAccount {
                        ViewThatFits(
                            in: .horizontal
                        ) {
                            HStack(spacing: 12) {
                                firstNameField
                                lastNameField
                            }

                            VStack(spacing: 12) {
                                firstNameField
                                lastNameField
                            }
                        }
                    }

                    TextField("Email address", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(OnboardingTheme.subtleFill, in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(OnboardingTheme.border, lineWidth: 1)
                        }

                    SecureField("Password", text: $password)
                        .textContentType(mode == .signIn ? .password : .newPassword)
                        .padding(14)
                        .background(OnboardingTheme.subtleFill, in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(OnboardingTheme.border, lineWidth: 1)
                        }

                    if mode == .createAccount {
                        Text("Use at least 12 characters with uppercase, lowercase and a number.")
                            .font(.caption2)
                            .foregroundStyle(OnboardingTheme.faintText)
                            .frame(maxWidth: .infinity, alignment: .leading)


                        SecureField("Confirm password", text: $confirmPassword)
                            .textContentType(.newPassword)
                            .padding(14)
                            .background(OnboardingTheme.subtleFill, in: RoundedRectangle(cornerRadius: 14))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(OnboardingTheme.border, lineWidth: 1)
                            }
                    }
                }
            }

            if mode == .createAccount {
                OnboardingCard {
                    Toggle(isOn: $acceptedLegal) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("I agree to the Terms and Privacy Policy")
                                .font(.subheadline.weight(.semibold))

                            HStack(spacing: 12) {
                                NavigationLink("Terms") {
                                    LegalDocumentView(kind: .terms)
                                }

                                NavigationLink("Privacy Policy") {
                                    LegalDocumentView(kind: .privacy)
                                }
                            }
                            .font(.caption)
                        }
                    }
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if mode == .signIn {
                Button("Forgot password?") {
                    showingReset = true
                }
                .font(.subheadline)
                .disabled(isSubmitting)
            }
        }
    }

    private var persistentSubmitBar: some View {
        VStack(spacing: 0) {
            Divider()
                .opacity(0.28)

            Button {
                submit()
            } label: {
                HStack(spacing: 9) {
                    if isSubmitting {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(
                            systemName:
                                mode == .signIn
                                    ? "arrow.right.circle.fill"
                                    : "person.crop.circle.badge.plus"
                        )
                        .font(
                            .system(
                                size: 16,
                                weight: .semibold
                            )
                        )
                    }

                    Text(
                        isSubmitting
                            ? (mode == .signIn
                                ? ATHLTHLocalization.choose(english: "Signing In…", norwegian: "Logger inn…")
                                : ATHLTHLocalization.choose(english: "Creating Account…", norwegian: "Oppretter konto…"))
                            : (mode == .signIn
                                ? "Sign In"
                                : "Create Account")
                    )
                    .font(.headline)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(
                OnboardingPrimaryButtonStyle()
            )
            .disabled(
                isSubmitting ||
                !submitRequirementsMet
            )
            .opacity(
                isSubmitting ||
                !submitRequirementsMet
                    ? 0.48
                    : 1
            )
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 10)
        }
        .background(.ultraThinMaterial)
    }

    private var submitRequirementsMet: Bool {
        let cleanEmail =
            email
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        guard
            cleanEmail.contains("@"),
            cleanEmail.contains("."),
            !password.isEmpty
        else {
            return false
        }

        guard mode == .createAccount else {
            return true
        }

        return !firstName
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .isEmpty &&
            !lastName
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty &&
            password.count >= 12 &&
            password == confirmPassword &&
            acceptedLegal
    }

    private var firstNameField: some View {
        TextField(
            ATHLTHLocalization.choose(english: "First name", norwegian: "Fornavn"),
            text: $firstName
        )
        .textContentType(.givenName)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .padding(14)
        .background(
            OnboardingTheme.subtleFill,
            in: RoundedRectangle(
                cornerRadius: 14
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 14
            )
            .stroke(
                OnboardingTheme.border,
                lineWidth: 1
            )
        }
    }

    private var lastNameField: some View {
        TextField(
            ATHLTHLocalization.choose(english: "Last name", norwegian: "Etternavn"),
            text: $lastName
        )
        .textContentType(.familyName)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .padding(14)
        .background(
            OnboardingTheme.subtleFill,
            in: RoundedRectangle(
                cornerRadius: 14
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 14
            )
            .stroke(
                OnboardingTheme.border,
                lineWidth: 1
            )
        }
    }

    private var confirmationState: some View {
        VStack(spacing: 18) {
            Spacer().frame(height: 28)

            Image(systemName: "envelope.badge.fill")
                .font(.system(size: 70))
                .foregroundStyle(OnboardingTheme.accent)

            Text("Check your email")
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)

            Text(ATHLTHLocalization.choose(english: "We sent a confirmation link to \(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()). Open it on this iPhone to verify your address and return to ATHLTH.", norwegian: "Vi har sendt en bekreftelse til \(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()). Åpne lenken på denne iPhonen for å bekrefte adressen og gå tilbake til ATHLTH."))
                .font(.subheadline)
                .foregroundStyle(OnboardingTheme.mutedText)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            OnboardingCard {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Email verification required", systemImage: "checkmark.shield.fill")
                        .font(.headline)
                        .foregroundStyle(OnboardingTheme.success)

                    Text("Your ATHLTH account has been created, but sign-in is not completed until the email address is verified.")
                        .font(.caption)
                        .foregroundStyle(OnboardingTheme.mutedText)
                }
            }

            Button("Back to sign in") {
                mode = .signIn
                confirmationSent = false
                password = ""
                confirmPassword = ""
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
        }
    }

    private func passwordValidationMessage(_ value: String) -> String? {
        guard value.count >= 12 else {
            return ATHLTHLocalization.choose(english: "Password must contain at least 12 characters.", norwegian: "Passordet må ha minst 12 tegn.")
        }

        guard value.contains(where: { $0.isLowercase }),
              value.contains(where: { $0.isUppercase }),
              value.contains(where: { $0.isNumber })
        else {
            return ATHLTHLocalization.choose(english: "Password must include uppercase, lowercase and a number.", norwegian: "Passordet må ha store og små bokstaver og et tall.")
        }

        return nil
    }

    private func submit() {
        errorMessage = nil

        let cleanEmail = email
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = ATHLTHLocalization.choose(english: "Enter a valid email address.", norwegian: "Skriv inn en gyldig e-postadresse.")
            return
        }

        guard !password.isEmpty else {
            errorMessage = ATHLTHLocalization.choose(english: "Enter your password.", norwegian: "Skriv inn passordet ditt.")
            return
        }

        if mode == .createAccount {
            if let validationMessage = passwordValidationMessage(password) {
                errorMessage = validationMessage
                return
            }

            let cleanFirstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLastName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !cleanFirstName.isEmpty, !cleanLastName.isEmpty else {
                errorMessage = ATHLTHLocalization.choose(english: "Enter your first and last name.", norwegian: "Skriv inn fornavn og etternavn.")
                return
            }

            guard password == confirmPassword else {
                errorMessage = ATHLTHLocalization.choose(english: "The passwords do not match.", norwegian: "Passordene er ikke like.")
                return
            }

            guard acceptedLegal else {
                errorMessage = ATHLTHLocalization.choose(english: "Please accept the Terms and Privacy Policy.", norwegian: "Du må godta bruksvilkårene og personvernerklæringen.")
                return
            }
        }

        Task {
            isSubmitting = true
            defer { isSubmitting = false }

            do {
                switch mode {
                case .signIn:
                    let bootstrap = try await accountService.signIn(
                        email: cleanEmail,
                        password: password
                    )

                    let usernameSeedFallback =
                        bootstrap.profile.username == nil &&
                        bootstrap.profile.displayName == nil
                            ? cleanEmail
                            : nil

                    onAuthenticated(bootstrap, usernameSeedFallback)
                    dismiss()

                case .createAccount:
                    let outcome = try await accountService.signUp(
                        email: cleanEmail,
                        password: password,
                        firstName: firstName,
                        lastName: lastName
                    )

                    switch outcome {
                    case .confirmationRequired:
                        email = cleanEmail
                        confirmationSent = true

                    case .authenticated(let bootstrap):
                        let usernameSeedFallback =
                            bootstrap.profile.username == nil &&
                            bootstrap.profile.displayName == nil
                                ? cleanEmail
                                : nil

                        onAuthenticated(bootstrap, usernameSeedFallback)
                        dismiss()
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

enum EmailAuthMode: String, CaseIterable, Identifiable {
    case signIn
    case createAccount

    var id: String { rawValue }

    var title: String {
        switch self {
        case .signIn: return ATHLTHLocalization.choose(english: "Sign In", norwegian: "Logg inn")
        case .createAccount: return ATHLTHLocalization.choose(english: "Create Account", norwegian: "Opprett konto")
        }
    }
}

private struct PasswordResetRequestView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: SupabaseAccountService

    @State private var email: String
    @State private var sent = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    init(initialEmail: String) {
        _email = State(initialValue: initialEmail)
    }

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label("Check your email", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(OnboardingTheme.success)

                        Text(ATHLTHLocalization.choose(english: "If an ATHLTH account exists for this email address, a password-reset link has been sent. Open the link on this iPhone to return to ATHLTH and choose a new password.", norwegian: "Hvis det finnes en ATHLTH-konto med denne e-postadressen, har vi sendt en lenke for nytt passord. Åpne lenken på denne iPhonen for å velge et nytt passord."))
                            .font(.subheadline)
                            .foregroundStyle(OnboardingTheme.mutedText)
                    }
                } else {
                    Section {
                        TextField("Email address", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    if let errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        Button {
                            sendReset()
                        } label: {
                            if isSubmitting {
                                ProgressView()
                            } else {
                                Text("Send reset link")
                            }
                        }
                        .disabled(isSubmitting || !email.contains("@"))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OnboardingBackground().ignoresSafeArea())
            .tint(OnboardingTheme.accent)
            .preferredColorScheme(.light)
            .navigationTitle("Reset Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func sendReset() {
        let cleanEmail = email
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = ATHLTHLocalization.choose(english: "Enter a valid email address.", norwegian: "Skriv inn en gyldig e-postadresse.")
            return
        }

        Task {
            isSubmitting = true
            errorMessage = nil
            defer { isSubmitting = false }

            do {
                try await accountService.sendPasswordReset(email: cleanEmail)
                sent = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
