import AuthenticationServices
import SwiftUI
import UIKit

private enum ConnectionStage {
    case device
    case appleHealth
}

private enum GoalsStage: Equatable {
    case workoutMode
    case trainingStyle
    case goalSelection
}

struct OnboardingFlowView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore
    @EnvironmentObject private var accountService: SupabaseAccountService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @State private var step: OnboardingStep = .account
    @State private var introTime = OnboardingIntro.openingTime
    @State private var introPhoto: UIImage?
    /// The clock and the battery are dark on the white start image.
    @State private var introIsWhite = OnboardingIntro.openingTime < 0
    @State private var username = ""
    @State private var selectedGoal: AchievementGoal?
    @State private var selectedGoalFocus: GoalFocusArea?
    @State private var selectedTrainingFocus: TrainingFocus?
    @State private var interests: Set<ATHLTHInterest> = []
    @State private var allowPersonalizedOffers = false
    @State private var importedHealthDetails: HealthProfileBasics = .empty
    @State private var healthRequestInProgress = false
    @State private var appleHealthSkipped = false
    @State private var showingEmailAuth = false
    @State private var legalDocument: LegalDocumentKind?
    @State private var usernameSuggestions: [String] = []
    @State private var usernameValidation: UsernameValidationState = .idle
    @State private var usernameClaimError: String?
    @State private var authenticationError: String?
    @State private var appleSignInInProgress = false
    @State private var skipInProgress = false
    @State private var onboardingCompletionError: String?
    @State private var finishingOnboarding = false
    @State private var showingWatchInstallHelp = false
    @State private var showingGarminSetup = false
    @State private var connectionStage: ConnectionStage = .device
    @State private var goalsStage: GoalsStage = .workoutMode
    @FocusState private var usernameFieldFocused: Bool

    private let usernameService = SupabaseUsernameAvailabilityService()

    private var usesWideTabletLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .pad &&
        horizontalSizeClass == .regular
    }

    var body: some View {
        ZStack {
            if step == .account {
                // Keep the login artwork at the window/root level so it can
                // paint underneath every safe-area inset. Constraining the
                // photo inside the account GeometryReader left the bottom
                // safe area showing the fallback background on iPhone.
                Color.black
                    .ignoresSafeArea()

                OnboardingHeroPhoto(
                    preparedImage: introPhoto,
                    captionBottom: accountCaptionBottom
                )
                .modifier(OnboardingIntroRoom(time: introTime))
                .ignoresSafeArea()

                OnboardingIntroDaylight(time: introTime)
                    .ignoresSafeArea()
            } else {
                OnboardingBackground()
                    .ignoresSafeArea()
            }

            if step == .account {
                accountStep
            } else {
                VStack(spacing: 0) {
                    progressHeader

                    ScrollView {
                        VStack(spacing: 22) {
                            content
                        }
                        .padding(
                            .horizontal,
                            usesWideTabletLayout
                                ? 36
                                : 24
                        )
                        .padding(.top, 16)
                        .padding(.bottom, 28)
                        .frame(
                            maxWidth:
                                usesWideTabletLayout
                                    ? 760
                                    : 680
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)

                    footer
                }
            }
        }
        .foregroundStyle(step == .account ? Color.white : OnboardingTheme.primaryText)
        .preferredColorScheme(step == .account && !introIsWhite ? .dark : .light)
        .onAppear {
            // Whoever signs in from here is taken to Home.
            ATHLTHRootOpening.startOver()
            skipIntroIfUnwanted()
        }
        .task(id: scenePhase) {
            await playIntroIfNeeded()
        }
        .task {
            if session.signedIn, !session.onboardingCompleted {
                if let bootstrap = try? await accountService.loadCurrentUser() {
                    let restoredNameSeed = await accountService.currentUserNameSeed()
                    routeAuthenticatedUser(
                        bootstrap,
                        usernameSeedFallback: restoredNameSeed
                    )
                } else if session.profile.username.isEmpty {
                    step = .username
                } else {
                    step = .goals
                }
            }

            guard health.hasRequestedAuthorization else { return }
            await health.refreshPersonalDetails()
            importedHealthDetails = health.personalDetails
        }
        .sheet(isPresented: $showingEmailAuth) {
            EmailAuthView { bootstrap, usernameSeedFallback in
                session.applyBackendBootstrap(bootstrap, method: .email)
                routeAuthenticatedUser(
                    bootstrap,
                    usernameSeedFallback: usernameSeedFallback
                )
            }
            // Prevent an accidental tap outside the iPad sheet or a swipe
            // gesture from discarding partially entered account information.
            // The explicit Close button remains available.
            .interactiveDismissDisabled(true)
        }
        .task(id: step) {
            switch step {
            case .username:
                await loadUsernameSuggestions()
            case .connections:
                usernameFieldFocused = false
                // Check the paired Watch immediately when selected, but never
                // make Watch connectivity a prerequisite for onboarding.
                if settings.trainingDeviceProvider == .appleWatch {
                    watchConnection.connect()
                } else {
                    watchConnection.refreshStatus()
                }
            case .goals, .ready:
                usernameFieldFocused = false
            default:
                break
            }
        }
        .task(id: username) {
            guard step == .username else { return }
            await validateUsernameAfterTyping()
        }
        .onChange(of: scenePhase) {
            guard scenePhase == .active,
                  step == .connections
            else {
                return
            }
            watchConnection.refreshStatus()
        }
        .sheet(item: $legalDocument) { document in
            NavigationStack {
                LegalDocumentView(kind: document)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                legalDocument = nil
                            }
                        }
                    }
            }
        }
        .sheet(isPresented: $showingWatchInstallHelp) {
            WatchInstallHelpView {
                showingWatchInstallHelp = false
                watchConnection.refreshStatus()
            }
        }
        .sheet(isPresented: $showingGarminSetup) {
            GarminOnboardingSetupView()
        }
    }

    /// The opening belongs to people who are about to sign in. It is left out
    /// for those who have asked for less motion or use VoiceOver.
    private func skipIntroIfUnwanted() {
        guard OnboardingIntro.frozenTime == nil else { return }
        if session.signedIn || reduceMotion || voiceOverEnabled || step != .account {
            introTime = OnboardingIntro.end
            introIsWhite = false
        }
    }

    private func playIntroIfNeeded() async {
        guard introTime < OnboardingIntro.end,
              OnboardingIntro.frozenTime == nil,
              scenePhase != .background
        else {
            return
        }

        // Wait until the app is really in front, but never stay on black.
        if scenePhase == .inactive {
            do {
                try await Task.sleep(for: .seconds(1.5))
            } catch {
                return
            }
        }

        OnboardingIntro.hasPlayed = true
        introPhoto = await OnboardingHeroPhoto.prepareImage()
        try? await Task.sleep(for: .milliseconds(100))

        introIsWhite = false
        withAnimation(
            .linear(duration: OnboardingIntro.end - OnboardingIntro.start)
        ) {
            introTime = OnboardingIntro.end
        }
    }

    private var progressHeader: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                if step != .account {
                    Button {
                        goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(OnboardingTheme.primaryText)
                            .frame(width: 40, height: 40)
                            .background(OnboardingTheme.card, in: Circle())
                            .overlay {
                                Circle()
                                    .stroke(OnboardingTheme.border, lineWidth: 1)
                            }
                            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 40, height: 40)
                }

                Spacer()

                ATHLTHBrandMark(size: .compact, showTagline: false)

                Spacer()

                if (step == .goals && goalsStage != .workoutMode) || step == .connections || step == .ready {
                    Button {
                        skipCurrentStep()
                    } label: {
                        Group {
                            if skipInProgress {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("Skip")
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                        .foregroundStyle(OnboardingTheme.mutedText)
                        .frame(minWidth: 40, minHeight: 40, alignment: .trailing)
                    }
                    .buttonStyle(.plain)
                    .disabled(skipInProgress)
                    .accessibilityLabel("Skip this step")
                } else {
                    Color.clear
                        .frame(width: 40, height: 40)
                }
            }

            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(
                            index <= step.rawValue
                                ? OnboardingTheme.accent
                                : Color.black.opacity(0.08)
                        )
                        .frame(height: 5)
                }
            }

            Text(ATHLTHLocalization.choose(english: "\(step.rawValue + 1) of 5", norwegian: "\(step.rawValue + 1) av 5"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(OnboardingTheme.mutedText)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .account:
            accountStep
        case .username:
            usernameStep
        case .goals:
            goalsStep
        case .connections:
            connectionsStep
        case .ready:
            readyStep
        }
    }

    private var accountStep: some View {
        GeometryReader { proxy in
            if UIDevice.current.userInterfaceIdiom == .pad &&
                proxy.size.width >= 700 {
                iPadAccountStep(proxy: proxy)
            } else {
                iPhoneAccountStep(proxy: proxy)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func iPhoneAccountStep(
        proxy: GeometryProxy
    ) -> some View {
        let foregroundWidth: CGFloat = 560
        let compactHeight =
            proxy.size.height < 720
        let narrowWidth =
            proxy.size.width < 380
        let horizontalPadding: CGFloat =
            narrowWidth ? 16 : 24
        // The logo keeps its place on the ceiling of the photo, whatever the
        // height of the phone and its status bar.
        let screenHeight =
            proxy.size.height +
                proxy.safeAreaInsets.top +
                proxy.safeAreaInsets.bottom
        let brandTopPadding: CGFloat =
            compactHeight
                ? 8
                : max(
                    14,
                    screenHeight * 0.098 -
                        proxy.safeAreaInsets.top
                )
        let spacerMinimum: CGFloat =
            compactHeight ? 36 : 150
        let screenMiddle = accountScreenMiddle(in: proxy)

        ZStack {
            accountForegroundGradients(
                captionBottom: accountCaptionBottom(
                    in: CGSize(width: proxy.size.width, height: screenHeight)
                )
            )
            .modifier(accountShade)

            // Small iPhones (SE-class) do not have enough vertical room for
            // the fixed login composition used on larger phones. Prefer the
            // full composition when it fits, then fall back to a scrollable
            // version instead of allowing the controls to be pushed offscreen.
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0) {
                    accountBrand(screenMiddle: screenMiddle)
                        .padding(
                            .top,
                            brandTopPadding
                        )

                    Spacer(
                        minLength:
                            spacerMinimum
                    )

                    accountSignInPanel

                    if let authenticationError {
                        accountAuthenticationError(
                            authenticationError
                        )
                    }

                    accountLegal
                        .padding(
                            .top,
                            compactHeight
                                ? 12
                                : 18
                        )
                        .padding(
                            .bottom,
                            max(
                                proxy
                                    .safeAreaInsets
                                    .bottom +
                                    8,
                                12
                            )
                        )
                }
                .frame(
                    maxWidth:
                        foregroundWidth
                )
                .padding(
                    .horizontal,
                    horizontalPadding
                )
                .frame(
                    width:
                        proxy.size.width,
                    height:
                        proxy.size.height
                )

                ScrollView {
                    VStack(spacing: 18) {
                        accountBrand(screenMiddle: screenMiddle)

                        accountSignInPanel

                        if let authenticationError {
                            accountAuthenticationError(
                                authenticationError
                            )
                        }

                        accountLegal
                    }
                    .frame(
                        maxWidth:
                            foregroundWidth
                    )
                    .padding(
                        .horizontal,
                        horizontalPadding
                    )
                    .padding(
                        .top,
                        max(
                            proxy
                                .safeAreaInsets
                                .top +
                                10,
                            16
                        )
                    )
                    .padding(
                        .bottom,
                        max(
                            proxy
                                .safeAreaInsets
                                .bottom +
                                18,
                            24
                        )
                    )
                    .frame(
                        maxWidth:
                            .infinity
                    )
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(
            width: proxy.size.width,
            height: proxy.size.height
        )
    }

    @ViewBuilder
    private func iPadAccountStep(
        proxy: GeometryProxy
    ) -> some View {
        let compactHeight = proxy.size.height < 720
        let contentWidth: CGFloat = min(
            max(proxy.size.width * 0.48, 480),
            560
        )
        let screenMiddle = accountScreenMiddle(in: proxy)

        ZStack {
            accountForegroundGradients(
                captionBottom: accountCaptionBottom(in: proxy.size)
            )
            .modifier(accountShade)

            // iPad gets its own foreground layout. The iPhone path above is
            // intentionally left independent so future tablet fixes cannot
            // alter the iPhone login screen.
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0) {
                    accountBrand(scale: 1.3, screenMiddle: screenMiddle)
                        .padding(.top, compactHeight ? 10 : 24)

                    Spacer(minLength: compactHeight ? 24 : 52)

                    accountSignInPanel

                    if let authenticationError {
                        accountAuthenticationError(authenticationError)
                    }

                    accountLegal
                        .padding(.top, compactHeight ? 12 : 18)
                }
                .frame(maxWidth: contentWidth)
                .padding(.horizontal, 36)
                .padding(
                    .bottom,
                    max(proxy.safeAreaInsets.bottom + 18, 24)
                )
                .frame(
                    width: proxy.size.width,
                    height: proxy.size.height,
                    alignment: .center
                )

                ScrollView {
                    VStack(spacing: 24) {
                        accountBrand(scale: 1.3, screenMiddle: screenMiddle)

                        accountSignInPanel

                        if let authenticationError {
                            accountAuthenticationError(authenticationError)
                        }

                        accountLegal
                    }
                    .frame(maxWidth: contentWidth)
                    .padding(.horizontal, 36)
                    .padding(.top, max(proxy.safeAreaInsets.top + 18, 24))
                    .padding(
                        .bottom,
                        max(proxy.safeAreaInsets.bottom + 24, 32)
                    )
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(
            width: proxy.size.width,
            height: proxy.size.height
        )
    }

    private var accountShade: OnboardingIntroReveal {
        OnboardingIntroReveal(time: introTime, interval: OnboardingIntro.shade)
    }

    /// The middle of the whole screen, safe areas included.
    private func accountScreenMiddle(in proxy: GeometryProxy) -> CGFloat {
        let insets = proxy.safeAreaInsets
        let frame = proxy.frame(in: .global)
        return frame.midY + (insets.bottom - insets.top) / 2
    }

    /// How far down the tagline reaches, measured from the top of the screen.
    private func accountCaptionBottom(in screen: CGSize) -> CGFloat {
        if usesWideTabletLayout { return 196 }
        return screen.height < 740 ? 138 : screen.height * 0.098 + 111
    }

    @ViewBuilder
    private func accountForegroundGradients(captionBottom: CGFloat) -> some View {
        ZStack {
            // The ceiling stays dark all the way down to the tagline and then
            // lets the sky through.
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.50), location: 0),
                    .init(color: .black.opacity(0.50), location: 0.49),
                    .init(color: .black.opacity(0.36), location: 0.60),
                    .init(color: .black.opacity(0.22), location: 0.73),
                    .init(color: .black.opacity(0.08), location: 0.88),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: captionBottom * 1.57)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()

            LinearGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(0.06),
                    Color.black.opacity(0.76)
                ],
                startPoint: UnitPoint(x: 0.5, y: 0.50),
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func accountAuthenticationError(
        _ authenticationError: String
    ) -> some View {
        Label(
            authenticationError,
            systemImage: "exclamationmark.circle.fill"
        )
        .font(.caption)
        .foregroundStyle(.red)
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accountBrand(
        scale: CGFloat = 1,
        screenMiddle: CGFloat
    ) -> some View {
        let tagline = ATHLTHLocalization.choose(
            english: "Your body. Your data. Your progress.",
            norwegian: "Din kropp. Dine data. Din fremgang."
        )

        return VStack(spacing: 18 * scale) {
            OnboardingLoginLockup(
                time: introTime,
                scale: scale,
                screenMiddle: screenMiddle
            )

            Text(verbatim: tagline)
                .font(.system(size: 14 * scale, weight: .regular))
                .tracking(0.35 * scale)
                .foregroundStyle(OnboardingTheme.loginTagline)
                .shadow(color: .black.opacity(0.5), radius: 4, x: 0, y: 1)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .modifier(
                    OnboardingIntroReveal(
                        time: introTime,
                        interval: OnboardingIntro.tagline
                    )
                )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "ATHLTH. \(tagline)"))
    }

    private var accountSignInPanel: some View {
        VStack(spacing: 13) {
            SignInWithAppleButton(.continue) { request in
                authenticationError = nil
                accountService.prepareAppleSignIn(request)
            } onCompletion: { result in
                handleAppleAuthorization(result)
            }
            .signInWithAppleButtonStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .clipShape(Capsule())
            .overlay {
                Capsule()
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.24), radius: 12, x: 0, y: 7)
            .disabled(appleSignInInProgress)

            Button {
                showingEmailAuth = true
            } label: {
                Label("Continue with Email", systemImage: "envelope")
                    .font(.system(size: 18, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.13),
                        Color.white.opacity(0.065)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.62),
                                OnboardingTheme.accent.opacity(0.28),
                                Color.white.opacity(0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
            }
        }
        .padding(15)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.10),
                                    OnboardingTheme.accent.opacity(0.045),
                                    Color.black.opacity(0.16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.46),
                            OnboardingTheme.accent.opacity(0.18),
                            Color.white.opacity(0.16)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
        .shadow(color: .black.opacity(0.30), radius: 28, x: 0, y: 16)
        .modifier(
            OnboardingIntroReveal(
                time: introTime,
                interval: OnboardingIntro.buttons,
                rise: 14
            )
        )
    }

    private var accountLegal: some View {
        VStack(spacing: 8) {
            Text("By continuing, you agree to ATHLTH’s")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.66))

            HStack(spacing: 12) {
                Button("Terms of Service") {
                    legalDocument = .terms
                }

                Text("·")
                    .foregroundStyle(.white.opacity(0.48))

                Button("Privacy Policy") {
                    legalDocument = .privacy
                }
            }
            .font(.caption.weight(.semibold))
            .tint(.white)
        }
        .multilineTextAlignment(.center)
        .modifier(
            OnboardingIntroReveal(
                time: introTime,
                interval: OnboardingIntro.legal
            )
        )
    }

    private var usernameStep: some View {
        VStack(alignment: .leading, spacing: 26) {
            onboardingTitle(
                ATHLTHLocalization.choose(english: "Choose your username", norwegian: "Velg brukernavn"),
                subtitle: ATHLTHLocalization.choose(english: "This is how friends will find you across ATHLTH.", norwegian: "Slik finner venner deg i ATHLTH.")
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("USERNAME")
                        .font(.caption2.weight(.bold))
                        .tracking(1.35)
                        .foregroundStyle(OnboardingTheme.mutedText)

                    Spacer()

                    Text("ATHLTH ID")
                        .font(.caption2.weight(.bold))
                        .tracking(1.15)
                        .foregroundStyle(OnboardingTheme.accent)
                }
                .padding(.horizontal, 2)

                HStack(spacing: 12) {
                    TextField("@username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($usernameFieldFocused)
                        .onSubmit {
                            usernameFieldFocused = false
                        }
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(OnboardingTheme.primaryText)
                        .onChange(of: username) {
                            username = UsernameGenerator.normalizedTypedUsername(username)
                        }

                    if !username.isEmpty {
                        Group {
                            switch usernameValidation {
                            case .checking:
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(OnboardingTheme.accent)

                            case .available:
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(OnboardingTheme.success)
                                    .frame(width: 30, height: 30)
                                    .background(
                                        OnboardingTheme.success.opacity(0.11),
                                        in: Circle()
                                    )

                            case .taken, .invalid:
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.red)
                                    .frame(width: 30, height: 30)
                                    .background(
                                        Color.red.opacity(0.08),
                                        in: Circle()
                                    )

                            case .idle:
                                EmptyView()
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 66)
                .background(
                    OnboardingTheme.card,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            usernameFieldFocused
                                ? OnboardingTheme.accent.opacity(0.52)
                                : usernameValidation == .available
                                    ? OnboardingTheme.success.opacity(0.34)
                                    : OnboardingTheme.border,
                            lineWidth: usernameFieldFocused ? 1.25 : 1
                        )
                }
                .shadow(
                    color: usernameFieldFocused
                        ? OnboardingTheme.accent.opacity(0.09)
                        : Color.black.opacity(0.045),
                    radius: usernameFieldFocused ? 18 : 12,
                    x: 0,
                    y: 7
                )

                HStack(spacing: 8) {
                    Text("3–20 characters · letters, numbers & _")
                        .font(.caption)
                        .foregroundStyle(OnboardingTheme.faintText)

                    Spacer()

                    if let title = usernameValidation.title, !username.isEmpty {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(
                                    usernameValidation == .available
                                        ? OnboardingTheme.success
                                        : usernameValidation == .checking
                                            ? OnboardingTheme.accent
                                            : Color.red
                                )
                                .frame(width: 5, height: 5)

                            Text(title)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(
                            usernameValidation == .available
                                ? OnboardingTheme.success
                                : usernameValidation == .checking
                                    ? OnboardingTheme.mutedText
                                    : Color.red
                        )
                    }
                }
                .padding(.horizontal, 3)
            }

            if !usernameSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Suggestions for you")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OnboardingTheme.primaryText)

                        Spacer()

                        Text("BASED ON YOUR NAME")
                            .font(.caption2.weight(.bold))
                            .tracking(0.9)
                            .foregroundStyle(OnboardingTheme.faintText)
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.adaptive(minimum: 145), spacing: 10)
                        ],
                        spacing: 10
                    ) {
                        ForEach(Array(usernameSuggestions.prefix(4)), id: \.self) { suggestion in
                            Button {
                                username = suggestion
                            } label: {
                                HStack(spacing: 8) {
                                    Text("@")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(OnboardingTheme.accent)

                                    Text(suggestion)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(OnboardingTheme.primaryText)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)

                                    Spacer(minLength: 4)

                                    Image(
                                        systemName: username == suggestion
                                            ? "checkmark"
                                            : "plus"
                                    )
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(
                                        username == suggestion
                                            ? OnboardingTheme.accent
                                            : OnboardingTheme.mutedText
                                    )
                                }
                                .padding(.horizontal, 13)
                                .frame(minHeight: 46)
                                .background(
                                    username == suggestion
                                        ? OnboardingTheme.selectedFill
                                        : OnboardingTheme.card,
                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .stroke(
                                            username == suggestion
                                                ? OnboardingTheme.accent.opacity(0.38)
                                                : OnboardingTheme.border,
                                            lineWidth: 1
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let usernameClaimError {
                Label(usernameClaimError, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var goalsStep: some View {
        switch goalsStage {
        case .workoutMode:
            workoutModeStep
        case .trainingStyle:
            trainingStyleStep
        case .goalSelection:
            goalSelectionStep
        }
    }

    private var workoutModeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            onboardingTitle(
                ATHLTHLocalization.choose(english: "Training on your terms", norwegian: "Trening på dine premisser"),
                subtitle: ATHLTHLocalization.choose(english: "How would you like to use ATHLTH?", norwegian: "Hvordan ønsker du å bruke ATHLTH?")
            )

            Text(ATHLTHLocalization.choose(english: "1 OF 3", norwegian: "1 AV 3"))
                .font(.caption2.weight(.bold))
                .tracking(1.15)
                .foregroundStyle(OnboardingTheme.faintText)

            onboardingSelectionCard(
                title: ATHLTHLocalization.choose(english: "Basic", norwegian: "Enkel"),
                subtitle: ATHLTHLocalization.choose(english: "Get moving with minimal setup and simple workout tracking.", norwegian: "Kom raskt i gang med minimalt oppsett og enkel treningsregistrering."),
                icon: "figure.walk",
                selected: false
            ) {
                chooseWorkoutMode(.basic)
            }

            onboardingSelectionCard(
                title: ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert"),
                subtitle: ATHLTHLocalization.choose(english: "Plan and customize your workouts with more control.", norwegian: "Planlegg og tilpass treningen med mer kontroll over detaljene."),
                icon: "slider.horizontal.3",
                selected: false
            ) {
                chooseWorkoutMode(.advanced)
            }

            Text(ATHLTHLocalization.choose(english: "You can change your choice at any time in Settings.", norwegian: "Du kan når som helst endre valget ditt i innstillingene."))
                .font(.footnote)
                .foregroundStyle(OnboardingTheme.mutedText)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func chooseWorkoutMode(_ preference: WorkoutSetupPreference) {
        guard goalsStage == .workoutMode else { return }
        settings.selectAccountWorkoutSetup(preference, ownerID: session.profile.userID)
        withAnimation(.easeInOut(duration: 0.22)) {
            goalsStage = .trainingStyle
        }
    }

    private var trainingStyleStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                onboardingTitle(
                    ATHLTHLocalization.choose(english: "How do you train?", norwegian: "Hvordan trener du?"),
                    subtitle: ATHLTHLocalization.choose(english: "Choose the training identity that fits you best. You can change it later.", norwegian: "Velg treningsprofilen som passer deg best. Du kan endre den senere.")
                )

                HStack(spacing: 7) {
                    Text("TRAINING PROFILE")
                    Text(ATHLTHLocalization.choose(english: "2 OF 3", norwegian: "2 AV 3"))
                }
                .font(.caption2.weight(.bold))
                .tracking(1.15)
                .foregroundStyle(OnboardingTheme.faintText)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ],
                spacing: 12
            ) {
                ForEach(TrainingFocus.allCases) { focus in
                    onboardingSelectionCard(
                        title: focus.title,
                        subtitle: focus.subtitle,
                        icon: focus.systemImage,
                        selected: selectedTrainingFocus == focus
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedTrainingFocus = focus
                        }

                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(180))
                            guard selectedTrainingFocus == focus,
                                  goalsStage == .trainingStyle
                            else {
                                return
                            }

                            withAnimation(.easeInOut(duration: 0.22)) {
                                goalsStage = .goalSelection
                            }
                        }
                    }
                }
            }
        }
    }

    private var goalSelectionStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                onboardingTitle(
                    goalSelectionTitle,
                    subtitle: selectedGoalFocus == nil
                        ? ATHLTHLocalization.choose(english: "Choose one area first. Your options will update without leaving this step.", norwegian: "Velg ett område først. Valgene oppdateres her.")
                        : ATHLTHLocalization.choose(english: "Choose one primary goal. This personalizes ATHLTH, but does not make it public.", norwegian: "Velg ett hovedmål. Det tilpasser ATHLTH til deg, men blir ikke synlig for andre.")
                )

                HStack(spacing: 7) {
                    Text("YOUR GOALS")
                    Text(ATHLTHLocalization.choose(english: "3 OF 3", norwegian: "3 AV 3"))
                }
                .font(.caption2.weight(.bold))
                .tracking(1.15)
                .foregroundStyle(OnboardingTheme.faintText)
            }

            if let selectedGoalFocus {
                HStack {
                    Text(selectedGoalFocus.title.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(OnboardingTheme.accent)

                    Spacer()

                    Button("Change focus") {
                        withAnimation(.easeInOut(duration: 0.20)) {
                            self.selectedGoalFocus = nil
                            selectedGoal = nil
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .buttonStyle(.plain)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12)
                    ],
                    spacing: 12
                ) {
                    ForEach(selectedGoalFocus.goals) { goal in
                        onboardingSelectionCard(
                            title: goal.title,
                            subtitle: goal.subtitle,
                            icon: goal.systemImage,
                            selected: selectedGoal == goal
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                selectedGoal = goal
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .trailing)))

                if selectedGoal != nil {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Also interested in")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(OnboardingTheme.primaryText)

                            Text("Choose at least one")
                                .font(.caption)
                                .foregroundStyle(OnboardingTheme.faintText)

                            Spacer()
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 120), spacing: 9)],
                            spacing: 9
                        ) {
                            ForEach(ATHLTHInterest.allCases) { interest in
                                let selected = interests.contains(interest)

                                Button {
                                    toggleInterest(interest)
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: interest.systemImage)
                                            .font(.system(size: 13, weight: .semibold))

                                        Text(interest.title)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)

                                        if selected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                        }
                                    }
                                    .foregroundStyle(
                                        selected
                                            ? OnboardingTheme.accent
                                            : OnboardingTheme.primaryText
                                    )
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 40)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        selected
                                            ? OnboardingTheme.selectedFill
                                            : OnboardingTheme.card,
                                        in: Capsule()
                                    )
                                    .overlay {
                                        Capsule()
                                            .stroke(
                                                selected
                                                    ? OnboardingTheme.accent.opacity(0.34)
                                                    : OnboardingTheme.border,
                                                lineWidth: 1
                                            )
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if interests.isEmpty {
                            Label(
                                "Choose at least one interest to continue, or use Skip.",
                                systemImage: "info.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(OnboardingTheme.mutedText)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12)
                    ],
                    spacing: 12
                ) {
                    ForEach(GoalFocusArea.allCases) { focus in
                        onboardingSelectionCard(
                            title: focus.title,
                            subtitle: focus.subtitle,
                            icon: focus.systemImage,
                            selected: false
                        ) {
                            withAnimation(.easeInOut(duration: 0.20)) {
                                selectedGoal = nil
                                selectedGoalFocus = focus
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .animation(.easeInOut(duration: 0.20), value: selectedGoalFocus)
        .animation(.easeInOut(duration: 0.16), value: selectedGoal)
    }

    @ViewBuilder
    private func onboardingSelectionCard(
        title: String,
        subtitle: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(
                            selected
                                ? OnboardingTheme.accent
                                : OnboardingTheme.primaryText
                        )
                        .frame(width: 38, height: 38)
                        .background(
                            selected
                                ? OnboardingTheme.accent.opacity(0.12)
                                : OnboardingTheme.subtleFill,
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )

                    Spacer()

                    Image(
                        systemName: selected
                            ? "checkmark.circle.fill"
                            : "circle"
                    )
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(
                        selected
                            ? OnboardingTheme.accent
                            : OnboardingTheme.faintText
                    )
                }

                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(OnboardingTheme.primaryText)
                    .multilineTextAlignment(.leading)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
            }
            .padding(15)
            .frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
            .background(
                selected
                    ? OnboardingTheme.selectedFill
                    : OnboardingTheme.card,
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        selected
                            ? OnboardingTheme.accent.opacity(0.42)
                            : OnboardingTheme.border,
                        lineWidth: selected ? 1.2 : 1
                    )
            }
            .shadow(
                color: selected
                    ? OnboardingTheme.accent.opacity(0.06)
                    : Color.black.opacity(0.035),
                radius: 12,
                x: 0,
                y: 6
            )
        }
        .buttonStyle(.plain)
    }

    private var goalSelectionTitle: String {
        guard let selectedGoalFocus else {
            return ATHLTHLocalization.choose(english: "What matters most right now?", norwegian: "Hva er viktigst akkurat nå?")
        }

        return goalDetailPrompt(for: selectedGoalFocus)
    }

    private func goalDetailPrompt(for focus: GoalFocusArea) -> String {
        switch focus {
        case .strengthBody:
            return ATHLTHLocalization.choose(english: "What would you like to change?", norwegian: "Hva vil du endre?")
        case .performance:
            return ATHLTHLocalization.choose(english: "What would you like to improve?", norwegian: "Hva vil du bli bedre på?")
        case .healthMovement:
            return ATHLTHLocalization.choose(english: "What would feel better day to day?", norwegian: "Hva vil gjøre hverdagen bedre?")
        case .recovery:
            return ATHLTHLocalization.choose(english: "What would you like to recover?", norwegian: "Hva vil du restituere bedre?")
        }
    }

    @ViewBuilder
    private var connectionsStep: some View {
        switch connectionStage {
        case .device:
            deviceConnectionStep
        case .appleHealth:
            appleHealthConnectionStep
        }
    }

    private var deviceConnectionStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                onboardingTitle(
                    ATHLTHLocalization.choose(english: "Your training devices", norwegian: "Treningsenhetene dine"),
                    subtitle: ATHLTHLocalization.choose(english: "Apple Watch is recommended for the full ATHLTH experience. You can always record a workout with iPhone.", norwegian: "Apple Watch gir den beste opplevelsen. Du kan alltid registrere økter med iPhone.")
                )

                HStack(spacing: 7) {
                    Text("DEVICES")
                    Text("1 OF 2")
                }
                .font(.caption2.weight(.bold))
                .tracking(1.15)
                .foregroundStyle(OnboardingTheme.faintText)
            }

            VStack(spacing: 12) {
                deviceChoiceCard(
                    provider: .appleWatch,
                    title: "Apple Watch",
                    subtitle: ATHLTHLocalization.choose(english: "Recommended for live heart rate, workouts and recovery insights.", norwegian: "Anbefalt for puls underveis, økter og innsikt i restitusjonen."),
                    icon: "applewatch",
                    badge: "RECOMMENDED",
                    status: appleWatchConnectionLabel,
                    statusTint: appleWatchConnectionTint,
                    infoAction: {
                        showingWatchInstallHelp = true
                    }
                )

                if settings.trainingDeviceProvider == .appleWatch,
                   !watchConnection.isReady {
                    Button {
                        showingWatchInstallHelp = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "applewatch")
                            Text(ATHLTHLocalization.choose(english: "Finish Apple Watch setup", norwegian: "Fullfør oppsettet av Apple Watch"))
                                .fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                }

                deviceChoiceCard(
                    provider: .garmin,
                    title: "Garmin",
                    subtitle: ATHLTHLocalization.choose(english: "Garmin Connect integration is coming soon.", norwegian: "Støtte for Garmin Connect kommer snart."),
                    icon: "watch.analog",
                    isAvailable: false,
                    badge: ATHLTHLocalization.choose(english: "COMING SOON", norwegian: "KOMMER SNART"),
                    status: ATHLTHLocalization.choose(english: "Setup will be required", norwegian: "Må settes opp"),
                    statusTint: OnboardingTheme.faintText,
                    infoAction: {
                        showingGarminSetup = true
                    }
                )

                deviceChoiceCard(
                    provider: .none,
                    title: "iPhone",
                    subtitle: ATHLTHLocalization.choose(english: "No Watch needed. Record runs and walks on iPhone, or log workouts manually.", norwegian: "Du trenger ikke klokke. Registrer løpe- og gåturer på iPhone, eller før inn økter selv."),
                    icon: "iphone",
                    status: settings.trainingDeviceProvider == .none
                        ? "iPhone recording"
                        : nil,
                    statusTint: OnboardingTheme.accent
                )
            }

            if settings.trainingDeviceProvider == .none {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "rectangle.3.group.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(OnboardingTheme.accent)
                        .padding(.top, 1)

                    Text(
                        ATHLTHLocalization.choose(english: "ATHLTH adapts to your setup. Apple Health can still power workouts, activity and compatible health insights. Watch-only sections stay hidden when they have no data, and if you skip Apple Health too, ATHLTH keeps the experience focused on features you can use without a wearable.", norwegian: "ATHLTH tilpasser seg oppsettet ditt. Apple Helse kan fortsatt gi økter, aktivitet og helseinnsikt. Det som krever klokke, skjules når det ikke finnes data. Hopper du også over Apple Helse, viser ATHLTH det du kan bruke uten klokke.")
                    )
                    .font(.caption)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .lineSpacing(2)
                }
                .padding(14)
                .background(
                    OnboardingTheme.accent.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }

            Text(ATHLTHLocalization.choose(english: "You can choose iPhone recording when starting a workout, even if Apple Watch is selected here.", norwegian: "Du kan velge iPhone når du starter en økt, selv om Apple Watch er valgt her."))
                .font(.caption)
                .foregroundStyle(OnboardingTheme.faintText)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
        }
    }

    private func deviceChoiceCard(
        provider: TrainingDeviceProvider,
        title: String,
        subtitle: String,
        icon: String,
        isAvailable: Bool = true,
        badge: String? = nil,
        status: String? = nil,
        statusTint: Color = OnboardingTheme.accent,
        infoAction: (() -> Void)? = nil
    ) -> some View {
        let selected = isAvailable && settings.trainingDeviceProvider == provider

        return HStack(spacing: 12) {
            Button {
                guard isAvailable else { return }

                withAnimation(.easeInOut(duration: 0.18)) {
                    settings.trainingDeviceProvider = provider
                }

                if provider != .appleWatch,
                   settings.preferredWorkoutCapture == .appleWatch {
                    settings.preferredWorkoutCapture = .iPhone
                }

                if provider == .appleWatch {
                    watchConnection.connect()
                }
            } label: {
                HStack(spacing: 17) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                !isAvailable
                                    ? Color.black.opacity(0.025)
                                    : selected
                                        ? OnboardingTheme.accent.opacity(0.11)
                                        : Color.black.opacity(0.035)
                            )
                            .frame(width: 72, height: 72)

                        Image(systemName: icon)
                            .font(.system(size: provider == .appleWatch ? 31 : 28, weight: .medium))
                            .foregroundStyle(
                                !isAvailable
                                    ? OnboardingTheme.faintText.opacity(0.55)
                                    : selected
                                        ? OnboardingTheme.accent
                                        : OnboardingTheme.primaryText.opacity(0.78)
                            )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        // Stack the badge below the device title so Apple Watch
                        // remains legible on compact phones and with larger text.
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(
                                    isAvailable
                                        ? OnboardingTheme.primaryText
                                        : OnboardingTheme.mutedText
                                )

                            if let badge {
                                Text(badge)
                                    .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
                                    .tracking(0.7)
                                    .foregroundStyle(OnboardingTheme.faintText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        Color.black.opacity(0.045),
                                        in: Capsule()
                                    )
                            }
                        }

                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(
                                isAvailable
                                    ? OnboardingTheme.mutedText
                                    : OnboardingTheme.faintText
                            )
                            .multilineTextAlignment(.leading)
                            .lineSpacing(2)

                        if let status {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(statusTint)
                                    .frame(width: 7, height: 7)

                                Text(status)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(statusTint)
                                    .lineLimit(2)
                            }
                            .padding(.top, 1)
                        }
                    }

                    Spacer(minLength: 2)

                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(
                            selected
                                ? OnboardingTheme.accent
                                : OnboardingTheme.faintText.opacity(0.72)
                        )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isAvailable)

            if let infoAction {
                Button(action: infoAction) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(OnboardingTheme.mutedText)
                        .frame(width: 38, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "\(title) setup details", norwegian: "Detaljer om oppsett av \(title)"))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(
            !isAvailable
                ? Color.black.opacity(0.025)
                : selected
                    ? OnboardingTheme.accent.opacity(0.045)
                    : OnboardingTheme.card,
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(
                    !isAvailable
                        ? OnboardingTheme.border.opacity(0.55)
                        : selected
                            ? OnboardingTheme.accent.opacity(0.52)
                            : OnboardingTheme.border,
                    lineWidth: selected ? 1.4 : 1
                )
        }
        .shadow(
            color: !isAvailable
                ? Color.clear
                : selected
                    ? OnboardingTheme.accent.opacity(0.09)
                    : Color.black.opacity(0.035),
            radius: selected ? 18 : 12,
            x: 0,
            y: 8
        )
        .accessibilityElement(children: .contain)
    }

    private var appleWatchConnectionLabel: String {
        switch watchConnection.state {
        case .checking:
            return "Checking connection…"
        case .unsupported:
            return ATHLTHLocalization.choose(english: "Apple Watch unavailable", norwegian: "Apple Watch er utilgjengelig")
        case .notPaired:
            return ATHLTHLocalization.choose(english: "Watch not connected", norwegian: "Klokken er ikke tilkoblet")
        case .appNotInstalled:
            return ATHLTHLocalization.choose(english: "Paired · ATHLTH app not installed", norwegian: "Tilkoblet · ATHLTH er ikke installert")
        case .ready:
            return watchConnection.isVerifiedForLiveLaunch
                ? ATHLTHLocalization.choose(english: "Watch connection verified", norwegian: "Tilkoblingen til klokken er bekreftet")
                : ATHLTHLocalization.choose(english: "Paired · ATHLTH installed", norwegian: "Tilkoblet · ATHLTH installert")
        }
    }

    private var appleWatchConnectionTint: Color {
        switch watchConnection.state {
        case .ready:
            return OnboardingTheme.success
        case .appNotInstalled, .notPaired:
            return .orange
        case .checking, .unsupported:
            return OnboardingTheme.faintText
        }
    }

    private var appleHealthConnectionStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                onboardingTitle(
                    "Connect Apple Health",
                    subtitle: ATHLTHLocalization.choose(english: "Bring your health and workout data into ATHLTH.", norwegian: "Ta med helse- og treningsdataene dine inn i ATHLTH.")
                )

                HStack(spacing: 7) {
                    Text("APPLE HEALTH")
                    Text("2 OF 2")
                }
                .font(.caption2.weight(.bold))
                .tracking(1.15)
                .foregroundStyle(OnboardingTheme.faintText)
            }

            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(red: 0.90, green: 0.25, blue: 0.34).opacity(0.09))
                            .frame(width: 78, height: 78)

                        Image(systemName: "heart.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(Color(red: 0.90, green: 0.25, blue: 0.34))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            health.hasRequestedAuthorization
                                ? ATHLTHLocalization.choose(english: "Apple Health setup finished", norwegian: "Apple Helse er satt opp")
                                : ATHLTHLocalization.choose(english: "Your health. In one place.", norwegian: "Helsen din. På ett sted.")
                        )
                        .font(.title3.weight(.bold))
                        .foregroundStyle(OnboardingTheme.primaryText)

                        Text(
                            health.hasRequestedAuthorization
                                ? ATHLTHLocalization.choose(english: "You can change Health access anytime in iPhone Settings.", norwegian: "Du kan når som helst endre tilgangen til Helse i iPhone-innstillingene.")
                                : ATHLTHLocalization.choose(english: "Choose exactly what ATHLTH is allowed to read.", norwegian: "Velg nøyaktig hva ATHLTH får lese.")
                        )
                        .font(.subheadline)
                        .foregroundStyle(OnboardingTheme.mutedText)
                        .lineSpacing(2)
                    }
                }

                VStack(spacing: 0) {
                    healthBenefitRow(
                        icon: "figure.run",
                        title: ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter"),
                        detail: ATHLTHLocalization.choose(english: "Training history, duration, distance and routes", norwegian: "Treningshistorikk, varighet, distanse og ruter")
                    )

                    Divider().padding(.leading, 42)

                    healthBenefitRow(
                        icon: "heart.text.square",
                        title: ATHLTHLocalization.choose(english: "Heart & recovery", norwegian: "Hjerte og restitusjon"),
                        detail: ATHLTHLocalization.choose(english: "Heart rate, resting heart rate and recovery signals", norwegian: "Puls, hvilepuls og tegn på restitusjon")
                    )

                    Divider().padding(.leading, 42)

                    healthBenefitRow(
                        icon: "bed.double.fill",
                        title: ATHLTHLocalization.choose(english: "Sleep & activity", norwegian: "Søvn og aktivitet"),
                        detail: ATHLTHLocalization.choose(english: "Sleep and activity data that helps complete the picture", norwegian: "Søvn- og aktivitetsdata som gir et helt bilde")
                    )
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(OnboardingTheme.accent)
                        .padding(.top, 2)

                    Text("ATHLTH only requests the Health data needed for the features you use. Apple Health access is optional.")
                        .font(.caption)
                        .foregroundStyle(OnboardingTheme.faintText)
                        .lineSpacing(2)
                }
                .padding(14)
                .background(
                    OnboardingTheme.accent.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .padding(20)
            .background(
                OnboardingTheme.card,
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(OnboardingTheme.border, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.05), radius: 20, x: 0, y: 10)

            if let healthError = health.authorizationError {
                Label(healthError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
            } else if let backgroundError = health.backgroundSyncError {
                Label(
                    ATHLTHLocalization.choose(english: "Background Health sync needs attention: \(backgroundError)", norwegian: "Synkroniseringen med Apple Helse trenger tilsyn: \(backgroundError)"),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.horizontal, 4)
            }

            if importedHealthDetails.hasAnyValue {
                Text(importedHealthSummary)
                    .font(.caption2)
                    .foregroundStyle(OnboardingTheme.faintText)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func healthBenefitRow(
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(OnboardingTheme.accent)
                .frame(width: 30, height: 30)
                .background(
                    OnboardingTheme.accent.opacity(0.08),
                    in: Circle()
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OnboardingTheme.primaryText)

                Text(detail)
                    .font(.caption)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .lineSpacing(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
    }

    private var readyStep: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(OnboardingTheme.success.opacity(0.10))
                        .frame(width: 82, height: 82)

                    Circle()
                        .stroke(OnboardingTheme.success.opacity(0.16), lineWidth: 1)
                        .frame(width: 82, height: 82)

                    Image(systemName: "checkmark")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(OnboardingTheme.success)
                }

                Text("SETUP COMPLETE")
                    .font(.caption2.weight(.bold))
                    .tracking(1.8)
                    .foregroundStyle(OnboardingTheme.success)
                    .padding(.top, 4)

                Text("You’re ready")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(OnboardingTheme.primaryText)

                Text(readyGoalMessage)
                    .font(.subheadline)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 330)
            }
            .padding(.top, 14)

            VStack(alignment: .leading, spacing: 0) {
                Text("YOUR SETUP")
                    .font(.caption2.weight(.bold))
                    .tracking(1.25)
                    .foregroundStyle(OnboardingTheme.faintText)
                    .padding(.bottom, 12)

                if let selectedGoal {
                    readySetupRow(
                        title: ATHLTHLocalization.choose(english: "Primary goal", norwegian: "Hovedmål"),
                        value: selectedGoal.title,
                        icon: selectedGoal.systemImage,
                        tint: OnboardingTheme.accent,
                        complete: true
                    )
                }

                Divider()
                    .padding(.leading, 44)

                readySetupRow(
                    title: "Apple Health",
                    value: readyAppleHealthSummary,
                    icon: "heart.fill",
                    tint: readyAppleHealthTint,
                    complete: readyAppleHealthConnected
                )

                Divider()
                    .padding(.leading, 44)

                readySetupRow(
                    title: ATHLTHLocalization.choose(english: "Training device", norwegian: "Treningsenhet"),
                    value: readyDeviceSummary,
                    icon: settings.trainingDeviceProvider.systemImage,
                    tint: OnboardingTheme.accent,
                    complete:
                        settings.trainingDeviceProvider != .appleWatch ||
                        watchConnection.isReady
                )
            }
            .padding(18)
            .background(
                OnboardingTheme.card,
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(OnboardingTheme.border, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.045), radius: 18, x: 0, y: 9)
            .padding(.top, 30)

            Text("You can update your goals and connections anytime in ATHLTH.")
                .font(.caption2)
                .foregroundStyle(OnboardingTheme.faintText)
                .multilineTextAlignment(.center)
                .padding(.top, 14)

            Spacer(minLength: 54)

            Button {
                Task {
                    await finishOnboarding()
                }
            } label: {
                HStack {
                    Spacer()
                    Text("Continue")
                        .font(.headline)
                    Image(systemName: "arrow.right")
                    Spacer()
                }
                .padding(.vertical, 5)
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
            .disabled(finishingOnboarding)

            if let onboardingCompletionError {
                Label(onboardingCompletionError, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.top, 10)
            }

            Spacer(minLength: 34)
        }
        .frame(maxWidth: .infinity, minHeight: 600)
    }

    private var readyAppleHealthConnected: Bool {
        guard health.authorizationError == nil,
              !appleHealthSkipped,
              health.hasRequestedAuthorization
        else {
            return false
        }

        return healthReadyForSummary || health.canWriteWorkouts
    }

    private var readyAppleHealthSummary: String {
        if appleHealthSkipped && !health.hasRequestedAuthorization {
            return ATHLTHLocalization.choose(english: "Not connected", norwegian: "Ikke tilkoblet")
        }

        if health.authorizationError != nil {
            return "Setup needs attention"
        }

        guard health.hasRequestedAuthorization else {
            return ATHLTHLocalization.choose(english: "Not connected", norwegian: "Ikke tilkoblet")
        }

        if readyAppleHealthConnected {
            return ATHLTHLocalization.choose(english: "Connected", norwegian: "Tilkoblet")
        }

        return ATHLTHLocalization.choose(english: "No readable Health data available", norwegian: "Ingen lesbare helsedata")
    }

    private var readyAppleHealthTint: Color {
        if readyAppleHealthConnected {
            return Color(red: 0.90, green: 0.25, blue: 0.34)
        }

        if health.authorizationError != nil {
            return .orange
        }

        return OnboardingTheme.faintText
    }

    private var readyDeviceSummary: String {
        switch settings.trainingDeviceProvider {
        case .appleWatch:
            return watchConnection.isReady
                ? ATHLTHLocalization.choose(english: "Apple Watch paired · ATHLTH installed", norwegian: "Apple Watch tilkoblet · ATHLTH installert")
                : ATHLTHLocalization.choose(english: "Apple Watch selected · finish setup when ready", norwegian: "Apple Watch valgt · fullfør oppsettet når du er klar")
        case .garmin:
            return "Garmin selected · authorization pending"
        case .none:
            return "iPhone · carry it throughout your workout"
        }
    }

    private var readyGoalMessage: String {
        guard let selectedGoal else {
            return ATHLTHLocalization.choose(english: "Your ATHLTH setup is complete.", norwegian: "Oppsettet av ATHLTH er ferdig.")
        }

        switch selectedGoal {
        case .loseWeight:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you build consistent habits around your body-weight goal.", norwegian: "ATHLTH er klar til å hjelpe deg med gode vaner for vektmålet ditt.")
        case .buildMuscle:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you train with more structure and track your progress.", norwegian: "ATHLTH er klar til å gi treningen mer struktur og følge fremgangen din.")
        case .getStronger:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you build strength and see your progress over time.", norwegian: "ATHLTH er klar til å hjelpe deg med å bli sterkere og se fremgangen over tid.")
        case .improveEndurance:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you build fitness, stamina and consistency.", norwegian: "ATHLTH er klar til å hjelpe deg med form, utholdenhet og jevn trening.")
        case .runBetter:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you run farther, faster and with better insight.", norwegian: "ATHLTH er klar til å hjelpe deg med å løpe lenger, raskere og med bedre innsikt.")
        case .moveMore:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you move more and build a more active routine.", norwegian: "ATHLTH er klar til å hjelpe deg med å bevege deg mer i hverdagen.")
        case .recoverySleep:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you understand recovery, sleep and readiness.", norwegian: "ATHLTH er klar til å hjelpe deg med å forstå restitusjon, søvn og dagsform.")
        case .mobility:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you move better and build lasting mobility.", norwegian: "ATHLTH er klar til å hjelpe deg med å bevege deg bedre og bli mykere.")
        case .event:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you prepare with purpose for what’s ahead.", norwegian: "ATHLTH er klar til å hjelpe deg med å forberede deg til det som kommer.")
        case .maintainHealth:
            return ATHLTHLocalization.choose(english: "ATHLTH is ready to help you stay active and maintain your fitness.", norwegian: "ATHLTH er klar til å hjelpe deg med å holde deg aktiv og i form.")
        }
    }

    private func readySetupRow(
        title: String,
        value: String,
        icon: String,
        tint: Color,
        complete: Bool
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(
                    tint.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(OnboardingTheme.faintText)

                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OnboardingTheme.primaryText)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if complete {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(OnboardingTheme.success)
                    .frame(width: 24, height: 24)
                    .background(
                        OnboardingTheme.success.opacity(0.10),
                        in: Circle()
                    )
            }
        }
        .padding(.vertical, 9)
    }

    private var healthReadyForSummary: Bool {
        importedHealthDetails.hasAnyValue ||
        !health.workouts.isEmpty ||
        health.sleep.totalAsleep > 0 ||
        health.heart.latestHeartRate != nil ||
        health.heart.restingHeartRate != nil ||
        health.heart.hrvMilliseconds != nil
    }

    private var footer: some View {
        VStack(spacing: 10) {
            switch step {
            case .account:
                EmptyView()

            case .username:
                footerButton(
                    title: ATHLTHLocalization.choose(english: "Continue", norwegian: "Fortsett"),
                    disabled: usernameValidation != .available
                ) {
                    claimUsernameAndContinue()
                }

            case .goals:
                switch goalsStage {
                case .workoutMode, .trainingStyle:
                    EmptyView()

                case .goalSelection:
                    footerButton(
                        title: ATHLTHLocalization.choose(english: "Continue", norwegian: "Fortsett"),
                        disabled:
                            selectedGoal == nil ||
                            interests.isEmpty
                    ) {
                        saveProfileData()
                        step = .connections
                    }

                    personalizedOffersFooter
                }

            case .connections:
                switch connectionStage {
                case .device:
                    footerButton(title: ATHLTHLocalization.choose(english: "Continue", norwegian: "Fortsett")) {
                        if settings.trainingDeviceProvider == .appleWatch {
                            watchConnection.connect()
                        }

                        if health.hasRequestedAuthorization {
                            // Health has already been through the iOS permission
                            // flow. Show the resulting status on the final
                            // summary instead of another Health confirmation page.
                            appleHealthSkipped = false
                            saveProfileData()
                            connectionStage = .device
                            step = .ready
                        } else {
                            connectionStage = .appleHealth
                        }
                    }

                case .appleHealth:
                    connectionsPrivacyFooter

                    if health.hasRequestedAuthorization {
                        footerButton(title: ATHLTHLocalization.choose(english: "Continue", norwegian: "Fortsett")) {
                            appleHealthSkipped = false
                            saveProfileData()
                            step = .ready
                        }
                    } else {
                        footerButton(
                            title: healthRequestInProgress
                                ? "Connecting…"
                                : "Connect Apple Health",
                            disabled: healthRequestInProgress
                        ) {
                            connectAppleHealth()
                        }

                        Button("Not now") {
                            appleHealthSkipped = true
                            saveProfileData()
                            step = .ready
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OnboardingTheme.mutedText)
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }

            case .ready:
                EmptyView()
            }
        }
        .frame(
            maxWidth:
                usesWideTabletLayout
                    ? 760
                    : .infinity
        )
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background(OnboardingTheme.card.opacity(0.97))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OnboardingTheme.border)
                .frame(height: 1)
        }
    }

    private var personalizedOffersFooter: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(OnboardingTheme.accent)
                    .frame(width: 28, height: 28)
                    .background(
                        OnboardingTheme.accent.opacity(0.10),
                        in: Circle()
                    )

                Text("Personalize offers from my selections")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OnboardingTheme.primaryText)

                Spacer()

                Toggle("", isOn: $allowPersonalizedOffers)
                    .labelsHidden()
                    .tint(OnboardingTheme.accent)
                    .scaleEffect(0.88)
            }

            Text("Optional · Uses only the goals and interests you choose here. Never Apple Health data.")
                .font(.caption2)
                .foregroundStyle(OnboardingTheme.faintText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 38)
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private func loadUsernameSuggestions() async {
        usernameSuggestions = await usernameService.suggestions(
            for: session.usernameSeed
        )
    }

    private func validateUsernameAfterTyping() async {
        usernameClaimError = nil

        guard !username.isEmpty else {
            usernameValidation = .idle
            return
        }

        guard UsernameGenerator.isValid(username) else {
            usernameValidation = .invalid
            return
        }

        usernameValidation = .checking

        do {
            try await Task.sleep(for: .milliseconds(350))
        } catch {
            return
        }

        guard !Task.isCancelled else { return }

        let available = await usernameService.isAvailable(username)
        usernameValidation = available ? .available : .taken
    }

    private func claimUsernameAndContinue() {
        Task {
            do {
                try await usernameService.claim(username)
                session.setPendingUsername(username)
                step = .goals
            } catch {
                usernameValidation = .taken
                usernameClaimError = error.localizedDescription
                await loadUsernameSuggestions()
            }
        }
    }

    @ViewBuilder
    private func footerButton(
        title: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(OnboardingPrimaryButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }

    @ViewBuilder
    private func onboardingTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(OnboardingTheme.primaryText)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(OnboardingTheme.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionsPrivacyFooter: some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(OnboardingTheme.accent)
                .frame(width: 32, height: 32)
                .background(
                    OnboardingTheme.accent.opacity(0.09),
                    in: Circle()
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Your health data stays private")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OnboardingTheme.primaryText)

                Text("Never published to your profile or shared with friends.")
                    .font(.caption2)
                    .foregroundStyle(OnboardingTheme.faintText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private var importedHealthSummary: String {
        var parts: [String] = []

        if let birthDate = importedHealthDetails.dateOfBirth {
            parts.append("Born \(birthDate.formatted(date: .abbreviated, time: .omitted))")
        }

        if let weight = importedHealthDetails.weightKilograms {
            parts.append(String(format: "%.1f kg", weight))
        }

        if let height = importedHealthDetails.heightCentimeters {
            parts.append("\(Int(height)) cm")
        }

        if let sex = importedHealthDetails.healthSex {
            parts.append(sex.title)
        }

        return parts.isEmpty ? ATHLTHLocalization.choose(english: "Apple Health data is available to ATHLTH.", norwegian: "ATHLTH har tilgang til data fra Apple Helse.") : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func connectionRow(
        title: String,
        subtitle: String,
        detail: String? = nil,
        icon: String,
        iconTint: Color,
        complete: Bool,
        actionTitle: String,
        actionDisabled: Bool = false,
        actionLoading: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 15) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(iconTint)
                .frame(width: 48, height: 48)
                .background(
                    iconTint.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(iconTint.opacity(0.12), lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(OnboardingTheme.primaryText)

                    if complete {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(OnboardingTheme.success)
                    }
                }

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(complete ? OnboardingTheme.success : OnboardingTheme.accent)
                            .frame(width: 5, height: 5)

                        Text(detail)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(OnboardingTheme.faintText)
                            .lineLimit(1)
                    }
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 8)

            Button {
                action()
            } label: {
                HStack(spacing: 6) {
                    if actionLoading {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Text(actionTitle)
                        .lineLimit(1)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    complete
                        ? OnboardingTheme.success
                        : OnboardingTheme.primaryText
                )
                .padding(.horizontal, 13)
                .frame(minHeight: 36)
                .background(
                    complete
                        ? OnboardingTheme.success.opacity(0.09)
                        : OnboardingTheme.subtleFill,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .stroke(
                            complete
                                ? OnboardingTheme.success.opacity(0.18)
                                : OnboardingTheme.border,
                            lineWidth: 1
                        )
                }
            }
            .buttonStyle(.plain)
            .disabled(actionDisabled)
            .opacity(actionDisabled && !actionLoading ? 0.68 : 1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .frame(minHeight: 92)
    }

    private func routeAuthenticatedUser(
        _ bootstrap: BackendUserBootstrap,
        usernameSeedFallback: String? = nil
    ) {
        if bootstrap.profile.onboardingCompleted {
            return
        }

        if let existingUsername = bootstrap.profile.username,
           !existingUsername.isEmpty {
            username = existingUsername
            step = .goals
        } else {
            let seed = bootstrap.profile.displayName
                ?? usernameSeedFallback
                ?? "athlete"
            session.setUsernameSeed(seed)
            step = .username
        }
    }

    private func handleAppleAuthorization(
        _ result: Result<ASAuthorization, Error>
    ) {
        Task {
            authenticationError = nil
            appleSignInInProgress = true
            defer { appleSignInInProgress = false }

            do {
                guard let credential = try result.get().credential
                    as? ASAuthorizationAppleIDCredential
                else {
                    throw SupabaseAccountError.invalidAppleCredential
                }

                let bootstrap = try await accountService.signInWithApple(
                    credential: credential
                )
                session.applyBackendBootstrap(bootstrap, method: .apple)

                let appleGivenName = credential.fullName?.givenName?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let storedAppleNameSeed = await accountService.currentUserNameSeed()
                let appleEmailSeed = credential.email?
                    .split(separator: "@")
                    .first
                    .map(String.init)
                let appleUsernameSeed =
                    (appleGivenName?.isEmpty == false ? appleGivenName : nil)
                    ?? storedAppleNameSeed
                    ?? appleEmailSeed

                routeAuthenticatedUser(
                    bootstrap,
                    usernameSeedFallback: appleUsernameSeed
                )
            } catch {
                authenticationError = error.localizedDescription
            }
        }
    }

    private func finishOnboarding() async {
        guard !finishingOnboarding else { return }
        finishingOnboarding = true
        defer { finishingOnboarding = false }
        onboardingCompletionError = nil
        let owner = accountService.currentUserID
        let profileID = session.profile.userID

        do {
            if owner != nil {
                try await accountService.markOnboardingComplete()
            }

            guard !Task.isCancelled, accountService.currentUserID == owner, session.profile.userID == profileID else { return }
            // Ask for the native iOS notification permission once the user has
            // finished onboarding. The final ATHLTH setup screen remains
            // visible behind the system prompt, and declining never blocks
            // entry into the app.
            let notificationsAllowed =
                await notifications.requestSystemNotificationPermissionIfNeeded()

            guard !Task.isCancelled, accountService.currentUserID == owner, session.profile.userID == profileID else { return }
            if notificationsAllowed {
                UIApplication.shared.registerForRemoteNotifications()
            }

            session.completeOnboarding()
        } catch {
            guard !Task.isCancelled, accountService.currentUserID == owner, session.profile.userID == profileID else { return }
            onboardingCompletionError = error.localizedDescription
        }
    }

    private func toggleInterest(_ interest: ATHLTHInterest) {
        if interests.contains(interest) {
            interests.remove(interest)
        } else {
            interests.insert(interest)
        }
    }

    private func skipCurrentStep() {
        guard !skipInProgress else { return }

        switch step {
        case .account:
            return

        case .username:
            return

        case .goals:
            guard goalsStage != .workoutMode else { return }
            saveProfileData()
            step = .connections

        case .connections:
            appleHealthSkipped = !health.hasRequestedAuthorization
            saveProfileData()
            connectionStage = .device
            step = .ready

        case .ready:
            skipInProgress = true
            Task {
                await finishOnboarding()
                skipInProgress = false
            }
        }
    }

    private func goBack() {
        if step == .connections, connectionStage == .appleHealth {
            connectionStage = .device
            return
        }

        if step == .goals {
            if goalsStage == .trainingStyle {
                withAnimation(.easeInOut(duration: 0.20)) {
                    goalsStage = .workoutMode
                }
                return
            }

            if goalsStage == .goalSelection,
               selectedGoalFocus != nil {
                withAnimation(.easeInOut(duration: 0.20)) {
                    selectedGoalFocus = nil
                    selectedGoal = nil
                }
                return
            }

            if goalsStage == .goalSelection {
                withAnimation(.easeInOut(duration: 0.20)) {
                    goalsStage = .trainingStyle
                }
                return
            }
        }

        guard let previous = OnboardingStep(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    private func connectAppleHealth() {
        guard !healthRequestInProgress else { return }

        Task {
            healthRequestInProgress = true
            appleHealthSkipped = false

            await health.requestAuthorization()
            await health.completeAuthorizationSetup()

            await health.configureBackgroundSync(
                allowed: settings.backgroundHealthSyncEnabled
            )

            await health.refreshAll()
            await health.refreshPersonalDetails()
            importedHealthDetails = health.personalDetails

            saveProfileData()
            healthRequestInProgress = false
            connectionStage = .device

            // The Health permission sheet is the interaction. Once iOS
            // returns to ATHLTH, go straight to the final setup summary rather
            // than showing a second near-identical Health confirmation page.
            withAnimation(.easeInOut(duration: 0.22)) {
                step = .ready
            }
        }
    }

    private func saveProfileData() {
        session.saveOnboardingProfile(
            OnboardingProfileData(
                dateOfBirth: importedHealthDetails.dateOfBirth,
                healthSex: importedHealthDetails.healthSex,
                weightKilograms: importedHealthDetails.weightKilograms,
                heightCentimeters: importedHealthDetails.heightCentimeters,
                personalDetailsSource: importedHealthDetails.hasAnyValue ? .appleHealth : .none,
                trainingFocus: selectedTrainingFocus,
                trainingFocusIDs: ProfileTrainingFocus.orderedIDs(
                    ProfileTrainingFocus.selections(
                        ids: nil,
                        fallback: selectedTrainingFocus
                    )
                ),
                currentGoal: selectedGoal.map { UserGoalRecord(type: $0) },
                interests: interests,
                personalizedOfferConsent: allowPersonalizedOffers ? .granted : .declined
            )
        )
    }
}

private struct WatchInstallHelpView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    let onCheckAgain: () -> Void

    private var state: AppleWatchConnectionState {
        watchConnection.state
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: watchHeaderIcon)
                        .font(.system(size: 42, weight: .medium))
                        .foregroundStyle(watchHeaderTint)

                    Text(watchHeaderTitle)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(OnboardingTheme.primaryText)

                    Text(watchHeaderDetail)
                        .font(.subheadline)
                        .foregroundStyle(OnboardingTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if state == .appNotInstalled {
                    VStack(alignment: .leading, spacing: 16) {
                        watchInstallStep(
                            number: "1",
                            title: ATHLTHLocalization.choose(english: "Open the Watch app", norwegian: "Åpne Watch-appen"),
                            detail: ATHLTHLocalization.choose(english: "ATHLTH opens Apple’s Watch app on this iPhone.", norwegian: "ATHLTH åpner Watch-appen på denne iPhonen.")
                        )

                        watchInstallStep(
                            number: "2",
                            title: "Find ATHLTH",
                            detail: ATHLTHLocalization.choose(english: "Scroll to Available Apps, then find ATHLTH.", norwegian: "Bla ned til Tilgjengelige apper og finn ATHLTH.")
                        )

                        watchInstallStep(
                            number: "3",
                            title: "Tap Install",
                            detail: ATHLTHLocalization.choose(english: "Install ATHLTH, then return here. We’ll check the Watch automatically.", norwegian: "Installer ATHLTH og kom tilbake hit. Vi sjekker klokken automatisk.")
                        )
                    }
                    .padding(18)
                    .background(
                        OnboardingTheme.card,
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(OnboardingTheme.border, lineWidth: 1)
                    }
                } else if state == .notPaired {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(
                            "Pair an Apple Watch in Apple’s Watch app first.",
                            systemImage: "link.badge.plus"
                        )
                        Label(
                            "Then return to ATHLTH and check again.",
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .font(.subheadline)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        OnboardingTheme.card,
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(OnboardingTheme.border, lineWidth: 1)
                    }
                }

                Spacer()

                if state == .appNotInstalled || state == .notPaired {
                    Button {
                        AppleWatchInstallSupport.openWatchApp()
                    } label: {
                        HStack {
                            Spacer()
                            Text(
                                state == .appNotInstalled
                                    ? ATHLTHLocalization.choose(english: "Install ATHLTH on Apple Watch", norwegian: "Installer ATHLTH på Apple Watch")
                                    : ATHLTHLocalization.choose(english: "Open Watch app", norwegian: "Åpne Watch-appen")
                            )
                            .font(.headline)
                            Image(
                                systemName:
                                    state == .appNotInstalled
                                        ? "arrow.down.app.fill"
                                        : "arrow.up.right"
                            )
                            Spacer()
                        }
                    }
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                }

                if state != .unsupported {
                    Button {
                        onCheckAgain()
                    } label: {
                        HStack {
                            Spacer()
                            Text(state == .ready ? "Refresh connection" : "Check again")
                                .font(.headline)
                            Image(systemName: "arrow.clockwise")
                            Spacer()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }

                Button("Done") {
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(OnboardingTheme.mutedText)
                .frame(maxWidth: .infinity)
            }
            .padding(24)
            .background(OnboardingBackground().ignoresSafeArea())
            .navigationTitle("Apple Watch")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.light)
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshAfterWatchAppReturn()
        }
    }

    private func refreshAfterWatchAppReturn() {
        watchConnection.connect()

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard watchConnection.state == .appNotInstalled else {
                return
            }

            watchConnection.connect()

            try? await Task.sleep(for: .seconds(2))
            guard watchConnection.state == .appNotInstalled else {
                return
            }

            watchConnection.connect()
        }
    }

    private var watchHeaderIcon: String {
        switch state {
        case .ready:
            return "checkmark.circle.fill"
        case .appNotInstalled:
            return "applewatch"
        case .notPaired:
            return "applewatch.slash"
        case .checking:
            return "arrow.clockwise"
        case .unsupported:
            return "exclamationmark.triangle.fill"
        }
    }

    private var watchHeaderTint: Color {
        switch state {
        case .ready:
            return OnboardingTheme.success
        case .appNotInstalled, .notPaired:
            return .orange
        case .checking, .unsupported:
            return OnboardingTheme.accent
        }
    }

    private var watchHeaderTitle: String {
        switch state {
        case .ready:
            return ATHLTHLocalization.choose(english: "Apple Watch connected", norwegian: "Apple Watch er tilkoblet")
        case .appNotInstalled:
            return ATHLTHLocalization.choose(english: "Install ATHLTH on Apple Watch", norwegian: "Installer ATHLTH på Apple Watch")
        case .notPaired:
            return ATHLTHLocalization.choose(english: "Apple Watch isn’t connected", norwegian: "Apple Watch er ikke tilkoblet")
        case .checking:
            return ATHLTHLocalization.choose(english: "Checking Apple Watch", norwegian: "Sjekker Apple Watch")
        case .unsupported:
            return ATHLTHLocalization.choose(english: "Apple Watch unavailable", norwegian: "Apple Watch er utilgjengelig")
        }
    }

    private var watchHeaderDetail: String {
        switch state {
        case .ready:
            return ATHLTHLocalization.choose(english: "Your paired Apple Watch has the ATHLTH companion app installed and is ready to use.", norwegian: "Apple Watch har ATHLTH installert og er klar til bruk.")
        case .appNotInstalled:
            return ATHLTHLocalization.choose(english: "Your Apple Watch is paired, but the ATHLTH Watch app still needs to be installed.", norwegian: "Apple Watch er tilkoblet, men ATHLTH må fortsatt installeres på klokken.")
        case .notPaired:
            return ATHLTHLocalization.choose(english: "ATHLTH can’t find a paired Apple Watch on this iPhone.", norwegian: "ATHLTH finner ingen Apple Watch koblet til denne iPhonen.")
        case .checking:
            return ATHLTHLocalization.choose(english: "ATHLTH is checking the paired Watch and companion-app installation.", norwegian: "ATHLTH sjekker klokken og om appen er installert.")
        case .unsupported:
            return ATHLTHLocalization.choose(english: "Apple Watch connectivity is not available on this device.", norwegian: "Apple Watch kan ikke kobles til denne enheten.")
        }
    }

    private func watchInstallStep(
        number: String,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(ATHLTHTheme.onPremiumAccent)
                .frame(width: 28, height: 28)
                .background(OnboardingTheme.accent, in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OnboardingTheme.primaryText)

                Text(detail)
                    .font(.caption)
                    .foregroundStyle(OnboardingTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct GarminOnboardingSetupView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "watch.analog")
                    .font(.system(size: 42, weight: .medium))
                    .foregroundStyle(OnboardingTheme.accent)

                Text("Garmin setup")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(OnboardingTheme.primaryText)

                Text(
                    "Garmin Connect support is not enabled yet. When it is released, this is where you’ll sign in, authorize ATHLTH and confirm the Garmin data you want to sync."
                )
                .font(.subheadline)
                .foregroundStyle(OnboardingTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 13) {
                    Label("Connect Garmin account", systemImage: "person.crop.circle.badge.checkmark")
                    Label("Choose permitted health and workout data", systemImage: "checklist")
                    Label("Confirm sync status before continuing", systemImage: "arrow.triangle.2.circlepath")
                }
                .font(.subheadline)
                .foregroundStyle(OnboardingTheme.mutedText)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    OnboardingTheme.card,
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(OnboardingTheme.border, lineWidth: 1)
                }

                Spacer()

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(OnboardingPrimaryButtonStyle())
            }
            .padding(24)
            .background(OnboardingBackground().ignoresSafeArea())
            .navigationTitle("Garmin")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.light)
    }
}
