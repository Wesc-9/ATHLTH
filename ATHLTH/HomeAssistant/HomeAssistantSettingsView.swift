import SwiftUI

struct HomeAssistantSettingsView: View {
    @EnvironmentObject private var homeAssistant:
        HomeAssistantConnectionStore

    @State private var manualAddress = ""
    @State private var pairingCode = ""
    @State private var alternateAddress = ""
    @State private var showingDisconnectConfirmation = false
    @State private var showsSharing = false
    @State private var showsConnection = false
    @State private var showsAdvanced = false
    @State private var isTesting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if homeAssistant.isPaired {
                    connectedCard
                    if homeAssistant.isIntegrationEnabled {
                        managementCard
                    }
                } else {
                    header
                    discoveryCard
                    manualConnectionCard
                    securityCard
                }

                if let error = homeAssistant.lastErrorMessage,
                   !error.isEmpty {
                    errorCard(error)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 36)
        }
        .background(ATHLTHTheme.canvasTop.ignoresSafeArea())
        .navigationTitle("Home Assistant")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if homeAssistant.isPaired {
                alternateAddress =
                    homeAssistant
                        .connectedAlternateURL?
                        .absoluteString
                    ?? ""
            } else {
                homeAssistant.startDiscovery()
            }
        }
        .onChange(
            of:
                homeAssistant
                    .connectedAlternateURL
        ) { _, value in
            alternateAddress =
                value?.absoluteString
                ?? ""
        }
        .onDisappear {
            homeAssistant.stopDiscovery()
        }
        .onChange(of: homeAssistant.shareOnlineStatus) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareWorkoutState) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareCompletedWorkouts) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareWorkoutRouteMap) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareRecovery) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareTrainingLoad) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareSleep) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareHRV) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareRestingHeartRate) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareRespiratoryRate) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareWeeklyProgress) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareNextWorkout) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareTrainingCalendar) { _, _ in
            clearDisabledValues()
        }
        .onChange(of: homeAssistant.shareGoals) { _, _ in
            clearDisabledValues()
        }
        .onChange(
            of: homeAssistant.shareLiveWorkoutDetails
        ) { _, _ in
            clearDisabledValues()
        }
        .onChange(
            of: homeAssistant.shareStrengthDetails
        ) { _, _ in
            clearDisabledValues()
        }
        .onChange(
            of: homeAssistant.shareMilestoneEvents
        ) { _, _ in
            clearDisabledValues()
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Disconnect Home Assistant?",
                norwegian: "Koble fra Home Assistant?"
            ),
            isPresented: $showingDisconnectConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                ATHLTHLocalization.choose(
                    english: "Disconnect",
                    norwegian: "Koble fra"
                ),
                role: .destructive
            ) {
                Task {
                    await homeAssistant.disconnect()
                    homeAssistant.startDiscovery()
                }
            }

            Button(
                ATHLTHLocalization.choose(
                    english: "Cancel",
                    norwegian: "Avbryt"
                ),
                role: .cancel
            ) {}
        } message: {
            Text(
                ATHLTHLocalization.choose(
                    english:
                        "ATHLTH will remove the Home Assistant pairing from this device.",
                    norwegian:
                        "ATHLTH fjerner Home Assistant-paringen fra denne enheten."
                )
            )
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        Color(
                            red: 0.12,
                            green: 0.58,
                            blue: 0.86
                        )
                        .opacity(0.12)
                    )
                    .frame(width: 62, height: 62)

                Image(systemName: "house.fill")
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(
                        Color(
                            red: 0.12,
                            green: 0.58,
                            blue: 0.86
                        )
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Home Assistant")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Connect ATHLTH to your home without copying API keys or long-lived tokens.",
                        norwegian:
                            "Koble ATHLTH til hjemmet ditt uten å kopiere API-nøkler eller langtids-tokens."
                    )
                )
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var connectedCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 13) {
                Image(systemName: "house.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Color(red: 0.12, green: 0.58, blue: 0.86))
                    .frame(width: 54, height: 54)
                    .background(Color(red: 0.12, green: 0.58, blue: 0.86).opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 4) {
                    Text(homeAssistant.connectedInstanceName ?? "Home Assistant")
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                    Label(connectionStatusTitle, systemImage: connectionStatusIcon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(connectionStatusColor)
                }
                Spacer(minLength: 0)
            }

            Divider()

            Toggle(isOn: Binding(
                get: { homeAssistant.isIntegrationEnabled },
                set: { enabled in
                    homeAssistant.setIntegrationEnabled(enabled)
                    if !enabled {
                        showsSharing = false
                        showsConnection = false
                        showsAdvanced = false
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Integration active", norwegian: "Aktiv integrasjon"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(homeAssistant.isIntegrationEnabled
                         ? ATHLTHLocalization.choose(english: "Uses your selected sharing settings", norwegian: "Bruker dine valgte delingsinnstillinger")
                         : ATHLTHLocalization.choose(english: "Sharing paused. Pairing is retained.", norwegian: "Deling stoppet. Paringen beholdes."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(ATHLTHTheme.accentDeep)

            if homeAssistant.isIntegrationEnabled {
                Divider()

                HStack(spacing: 8) {
                    Image(systemName: homeAssistant.connectedAlternateURL == nil ? "network" : "arrow.triangle.branch")
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    Text(homeAssistant.connectedAlternateURL == nil
                         ? ATHLTHLocalization.choose(english: "Configured connection", norwegian: "Konfigurert tilkobling")
                         : ATHLTHLocalization.choose(english: "Local + VPN / external", norwegian: "Lokal + VPN / ekstern"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Spacer(minLength: 0)
                    Button {
                        isTesting = true
                        Task {
                            await homeAssistant.sendConnectionTest()
                            isTesting = false
                        }
                    } label: {
                        if isTesting {
                            ProgressView()
                        } else {
                            Label(ATHLTHLocalization.choose(english: "Test", norwegian: "Test"), systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isTesting)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Test connection", norwegian: "Test tilkobling"))
                }
            } else {
                Button(role: .destructive) {
                    showingDisconnectConfirmation = true
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Remove pairing", norwegian: "Fjern paring"), systemImage: "link.badge.minus")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(18)
        .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(ATHLTHTheme.mutedText.opacity(0.15), lineWidth: 1)
        }
    }

    private var connectionStatusTitle: String {
        if !homeAssistant.isIntegrationEnabled {
            return ATHLTHLocalization.choose(english: "Deactivated", norwegian: "Deaktivert")
        }
        if case .error = homeAssistant.connectionState {
            return ATHLTHLocalization.choose(english: "Needs attention", norwegian: "Krever oppmerksomhet")
        }
        return homeAssistant.lastConnectionTestSucceeded
            ? ATHLTHLocalization.choose(english: "Connection verified", norwegian: "Tilkobling bekreftet")
            : ATHLTHLocalization.choose(english: "Paired", norwegian: "Paret")
    }

    private var connectionStatusIcon: String {
        if !homeAssistant.isIntegrationEnabled { return "pause.circle.fill" }
        if case .error = homeAssistant.connectionState { return "exclamationmark.circle.fill" }
        return "checkmark.shield.fill"
    }

    private var connectionStatusColor: Color {
        if !homeAssistant.isIntegrationEnabled { return ATHLTHTheme.mutedText }
        if case .error = homeAssistant.connectionState { return .orange }
        return ATHLTHTheme.vitality
    }

    private var activeSharingCount: Int {
        [
            homeAssistant.shareOnlineStatus, homeAssistant.shareWorkoutState,
            homeAssistant.shareCompletedWorkouts, homeAssistant.shareWorkoutRouteMap,
            homeAssistant.shareRecovery, homeAssistant.shareTrainingLoad,
            homeAssistant.shareSleep, homeAssistant.shareHRV,
            homeAssistant.shareRestingHeartRate, homeAssistant.shareRespiratoryRate,
            homeAssistant.shareWeeklyProgress, homeAssistant.shareNextWorkout,
            homeAssistant.shareTrainingCalendar, homeAssistant.shareGoals,
            homeAssistant.shareLiveWorkoutDetails, homeAssistant.shareStrengthDetails,
            homeAssistant.shareMilestoneEvents
        ].filter { $0 }.count
    }

    private var managementCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureGroup(isExpanded: $showsSharing) {
                sharingCard.padding(.top, 8)
            } label: {
                managementLabel(
                    icon: "slider.horizontal.3",
                    title: ATHLTHLocalization.choose(english: "Data sharing", norwegian: "Datadeling"),
                    subtitle: ATHLTHLocalization.choose(english: "\(activeSharingCount) enabled settings", norwegian: "\(activeSharingCount) aktive valg")
                )
            }
            Divider().padding(.vertical, 10)
            DisclosureGroup(isExpanded: $showsConnection) {
                connectionRoutesCard.padding(.top, 8)
                HStack(spacing: 8) {
                    if let local = homeAssistant.lastLocalConnectionTestSucceeded {
                        routeTestBadge(title: ATHLTHLocalization.choose(english: "Local", norwegian: "Lokal"), succeeded: local)
                    }
                    if let alternate = homeAssistant.lastAlternateConnectionTestSucceeded {
                        routeTestBadge(title: ATHLTHLocalization.choose(english: "VPN / external", norwegian: "VPN / ekstern"), succeeded: alternate)
                    }
                }
            } label: {
                managementLabel(
                    icon: "network",
                    title: ATHLTHLocalization.choose(english: "Connection", norwegian: "Tilkobling"),
                    subtitle: ATHLTHLocalization.choose(english: "Addresses and VPN", norwegian: "Adresser og VPN")
                )
            }
            Divider().padding(.vertical, 10)
            DisclosureGroup(isExpanded: $showsAdvanced) {
                syncTimingCard.padding(.top, 8)
                securityCard
                Button(role: .destructive) {
                    showingDisconnectConfirmation = true
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Remove pairing", norwegian: "Fjern paring"), systemImage: "link.badge.minus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderless)
            } label: {
                managementLabel(
                    icon: "gearshape",
                    title: ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert"),
                    subtitle: ATHLTHLocalization.choose(english: "Sync, security and pairing", norwegian: "Synkronisering, sikkerhet og paring")
                )
            }
        }
        .tint(ATHLTHTheme.accentDeep)
        .padding(16)
        .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func managementLabel(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 40, height: 40)
                .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(subtitle).font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var connectionRoutesCard: some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            Label(
                ATHLTHLocalization.choose(
                    english:
                        "Local + VPN connection",
                    norwegian:
                        "Lokal + VPN-tilkobling"
                ),
                systemImage:
                    "arrow.triangle.branch"
            )
            .font(.headline)
            .foregroundStyle(
                ATHLTHTheme.primaryText
            )

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "Keep the local Home Assistant address and add the address you use through VPN or externally. ATHLTH can then switch automatically when the preferred route is unavailable.",
                    norwegian:
                        "Behold den lokale Home Assistant-adressen og legg til adressen du bruker via VPN eller eksternt. ATHLTH kan da bytte automatisk når den foretrukne ruten ikke er tilgjengelig."
                )
            )
            .font(.caption)
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .fixedSize(
                horizontal: false,
                vertical: true
            )

            if let localURL =
                homeAssistant
                    .connectedInstanceURL {
                connectionRouteRow(
                    icon: "house.fill",
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "Local",
                            norwegian:
                                "Lokal"
                        ),
                    url: localURL
                )
            }

            Divider()

            VStack(
                alignment: .leading,
                spacing: 8
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "VPN / external address",
                        norwegian:
                            "VPN / ekstern adresse"
                    )
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )

                TextField(
                    "http://100.x.x.x:8123",
                    text:
                        $alternateAddress
                )
                .textInputAutocapitalization(
                    .never
                )
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(
                    .horizontal,
                    14
                )
                .frame(height: 48)
                .background(
                    ATHLTHTheme.canvasTop,
                    in: RoundedRectangle(
                        cornerRadius: 14,
                        style:
                            .continuous
                    )
                )

                Text(
                    ATHLTHLocalization.choose(
                        english: "Tailscale: enter http://100.x.x.x:8123 directly, or an HTTPS .ts.net address from Tailscale Serve. Your iPhone must be connected to your tailnet.",
                        norwegian: "Tailscale: legg inn http://100.x.x.x:8123 direkte, eller en HTTPS-adresse fra Tailscale Serve (.ts.net). iPhone må være koblet til tailnettet ditt."
                    )
                )
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)

                if HomeAssistantConnectionStore.isTailnetHTTPAddress(alternateAddress) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Direct Tailscale IP supported. Check that Tailscale is connected on your iPhone.",
                            norwegian: "Direkte Tailscale-IP støttes. Kontroller at Tailscale er tilkoblet på iPhone."
                        ),
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                HStack(spacing: 10) {
                    Button {
                        homeAssistant
                            .configureAlternateAddress(
                                alternateAddress
                            )

                        Task {
                            await homeAssistant
                                .sendConnectionTest()
                        }
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Save route",
                                norwegian:
                                    "Lagre rute"
                            ),
                            systemImage:
                                "checkmark"
                        )
                        .frame(
                            maxWidth:
                                .infinity
                        )
                    }
                    .buttonStyle(
                        .borderedProminent
                    )
                    .disabled(
                        alternateAddress
                            .trimmingCharacters(
                                in:
                                    .whitespacesAndNewlines
                            )
                            .isEmpty
                    )

                    if homeAssistant
                        .connectedAlternateURL != nil {
                        Button(
                            role:
                                .destructive
                        ) {
                            homeAssistant
                                .clearAlternateAddress()
                        } label: {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Remove",
                                    norwegian:
                                        "Fjern"
                                )
                            )
                        }
                        .buttonStyle(
                            .bordered
                        )
                    }
                }
            }

            if let alternateURL =
                homeAssistant
                    .connectedAlternateURL {
                connectionRouteRow(
                    icon:
                        "network.badge.shield.half.filled",
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "VPN / external",
                            norwegian:
                                "VPN / ekstern"
                        ),
                    url:
                        alternateURL
                )
            }

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "ATHLTH prefers your local address on Wi-Fi and your VPN / external address on other networks, with automatic fallback. Tailscale supports direct HTTP IP addresses (100.x.x.x) or HTTPS via Serve.",
                    norwegian:
                        "ATHLTH prioriterer lokaladressen på Wi-Fi og VPN-/eksternadressen på andre nett, med automatisk reserve. Tailscale støtter direkte HTTP til 100.x.x.x eller HTTPS via Serve."
                )
            )
            .font(.caption2)
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .fixedSize(
                horizontal: false,
                vertical: true
            )
        }
        .padding(18)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
    }

    private var syncTimingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 36, height: 36)
                    .background(
                        ATHLTHTheme.accentSoft,
                        in: RoundedRectangle(
                            cornerRadius: 11,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Update frequency",
                            norwegian: "Oppdateringsfrekvens"
                        )
                    )
                    .font(.headline)
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Choose how aggressively ATHLTH keeps routine Home Assistant sensors up to date.",
                            norwegian:
                                "Velg hvor aktivt ATHLTH skal holde vanlige Home Assistant-sensorer oppdatert."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }

                Spacer(minLength: 0)
            }

            Picker(
                ATHLTHLocalization.choose(
                    english: "Update frequency",
                    norwegian: "Oppdateringsfrekvens"
                ),
                selection:
                    $homeAssistant.syncMode
            ) {
                ForEach(
                    HomeAssistantSyncMode
                        .allCases
                ) { mode in
                    Text(mode.title)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(
                homeAssistant.syncMode.detail
            )
            .font(.caption)
            .foregroundStyle(
                ATHLTHTheme.mutedText
            )
            .fixedSize(
                horizontal: false,
                vertical: true
            )

            Label(
                ATHLTHLocalization.choose(
                    english:
                        "ATHLTH now skips unchanged snapshots automatically.",
                    norwegian:
                        "ATHLTH hopper nå automatisk over uendrede statusoppdateringer."
                ),
                systemImage: "checkmark.circle.fill"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(
                ATHLTHTheme.vitality
            )
        }
        .padding(18)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
    }

    private var sharingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Shared with Home Assistant",
                            norwegian: "Delt med Home Assistant"
                        ),
                        systemImage: "slider.horizontal.3"
                    )
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    Spacer()

                    Button {
                        homeAssistant.enableAllSharing()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Select all",
                                norwegian: "Velg alle"
                            ),
                            systemImage: "checkmark.circle"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Choose exactly which ATHLTH data is sent to your Home Assistant. Health-derived metrics stay off until you enable them.",
                        norwegian:
                            "Velg nøyaktig hvilke ATHLTH-data som sendes til Home Assistant. Helsedata er av til du selv slår dem på."
                    )
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Online status",
                    norwegian: "Online-status"
                ),
                detail: ATHLTHLocalization.choose(
                    english: "Show when ATHLTH is open on this iPhone. This status expires automatically if updates stop. Off by default.",
                    norwegian: "Vis når ATHLTH er åpen på denne iPhonen. Statusen utløper automatisk hvis oppdateringene stopper. Av som standard."
                ),
                icon: "circle.fill",
                isOn: $homeAssistant.shareOnlineStatus
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Active workout",
                    norwegian: "Aktiv økt"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Lets automations know when training starts and stops.",
                    norwegian:
                        "Lar automasjoner vite når trening starter og stopper."
                ),
                icon: "figure.run",
                isOn: $homeAssistant.shareWorkoutState
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Completed workouts",
                    norwegian: "Fullførte økter"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares workout name, type, duration and distance when available.",
                    norwegian:
                        "Deler navn, type, varighet og distanse når det finnes."
                ),
                icon: "checkmark.circle",
                isOn: $homeAssistant.shareCompletedWorkouts
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Workout route map",
                    norwegian: "Rutekart for fullførte økter"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the completed GPS route, an Apple Maps snapshot and route details with your Home Assistant. Location data is sent only after the workout ends. Off by default.",
                    norwegian:
                        "Deler den fullførte GPS-ruten, et Apple Maps-kart og rutedetaljer med Home Assistant. Posisjonsdata sendes først etter at økten er avsluttet. Av som standard."
                ),
                icon: "map.fill",
                isOn:
                    $homeAssistant
                        .shareWorkoutRouteMap
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon"),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares ATHLTH's 0–100 recovery score. Off by default.",
                    norwegian:
                        "Deler ATHLTH sin recovery-score fra 0–100. Av som standard."
                ),
                icon: "heart.text.square",
                isOn: $homeAssistant.shareRecovery
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Training load",
                    norwegian: "Belastning"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the recent-to-baseline training load ratio. Off by default.",
                    norwegian:
                        "Deler forholdet mellom nyere og normal treningsbelastning. Av som standard."
                ),
                icon: "chart.line.uptrend.xyaxis",
                isOn: $homeAssistant.shareTrainingLoad
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Sleep duration",
                    norwegian: "Søvnvarighet"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the latest sleep duration from Apple Health. Off by default.",
                    norwegian:
                        "Deler siste søvnvarighet fra Apple Health. Av som standard."
                ),
                icon: "bed.double.fill",
                isOn: $homeAssistant.shareSleep
            )

            sharingToggle(
                title: "HRV",
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the latest heart-rate variability value in milliseconds. Off by default.",
                    norwegian:
                        "Deler siste HRV-verdi i millisekunder. Av som standard."
                ),
                icon: "waveform.path.ecg",
                isOn: $homeAssistant.shareHRV
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Resting heart rate",
                    norwegian: "Hvilepuls"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the latest resting heart-rate value. Off by default.",
                    norwegian:
                        "Deler siste registrerte hvilepuls. Av som standard."
                ),
                icon: "heart.fill",
                isOn: $homeAssistant.shareRestingHeartRate
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Respiratory rate",
                    norwegian: "Respirasjon"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the latest respiratory-rate value. Off by default.",
                    norwegian:
                        "Deler siste registrerte respirasjonsfrekvens. Av som standard."
                ),
                icon: "lungs.fill",
                isOn: $homeAssistant.shareRespiratoryRate
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Weekly progress",
                    norwegian: "Ukens fremdrift"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares progress, training minutes and distance for the current training week.",
                    norwegian:
                        "Deler fremdrift, treningsminutter og distanse for inneværende treningsuke."
                ),
                icon: "calendar.badge.checkmark",
                isOn: $homeAssistant.shareWeeklyProgress
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Next workout",
                    norwegian: "Neste økt"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the title and scheduled time of the next planned workout.",
                    norwegian:
                        "Deler navn og tidspunkt for den neste planlagte økten."
                ),
                icon: "calendar.badge.clock",
                isOn: $homeAssistant.shareNextWorkout
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Training calendar",
                    norwegian: "Treningskalender"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares upcoming planned workouts with the Home Assistant calendar. Off by default.",
                    norwegian:
                        "Deler kommende planlagte økter med Home Assistant-kalenderen. Av som standard."
                ),
                icon: "calendar",
                isOn:
                    $homeAssistant
                        .shareTrainingCalendar
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Active goal",
                    norwegian: "Aktivt mål"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares the active goal, progress and days remaining. Off by default.",
                    norwegian:
                        "Deler aktivt mål, fremdrift og dager igjen. Av som standard."
                ),
                icon: "target",
                isOn: $homeAssistant.shareGoals
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Live workout details",
                    norwegian: "Live treningsdata"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares phase, elapsed time, distance, pace/speed, heart-rate zone and treadmill incline while training. GPS coordinates are never shared. Off by default.",
                    norwegian:
                        "Deler fase, tid, distanse, tempo/fart, pulssone og møllestigning under trening. GPS-koordinater deles aldri. Av som standard."
                ),
                icon: "waveform.path.ecg.rectangle",
                isOn:
                    $homeAssistant
                        .shareLiveWorkoutDetails
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "Live strength details",
                    norwegian: "Live styrkedata"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Shares current exercise, set, actual reps, weight, resistance, rest and rowing distance. Off by default.",
                    norwegian:
                        "Deler øvelse, sett, faktiske reps, vekt, motstand, pause og rodd distanse. Av som standard."
                ),
                icon: "dumbbell.fill",
                isOn:
                    $homeAssistant
                        .shareStrengthDetails
            )

            sharingToggle(
                title: ATHLTHLocalization.choose(
                    english: "PRs and milestones",
                    norwegian: "PR-er og milepæler"
                ),
                detail: ATHLTHLocalization.choose(
                    english:
                        "Lets Home Assistant react to personal records, achievements, completed goals and challenges. Off by default.",
                    norwegian:
                        "Lar Home Assistant reagere på personlige rekorder, achievements, fullførte mål og challenges. Av som standard."
                ),
                icon: "trophy.fill",
                isOn:
                    $homeAssistant
                        .shareMilestoneEvents
            )

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "Turning a category off also clears its current value from the ATHLTH entities in Home Assistant.",
                    norwegian:
                        "Når du slår av en kategori, fjernes også den gjeldende verdien fra ATHLTH-entitetene i Home Assistant."
                )
            )
            .font(.caption2)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    private func sharingToggle(
        title: String,
        detail: String,
        icon: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 34, height: 34)
                .background(
                    ATHLTHTheme.accentSoft,
                    in: RoundedRectangle(
                        cornerRadius: 10,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                Text(detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: isOn)
                .labelsHidden()
        }
    }

    private func clearDisabledValues() {
        guard homeAssistant.isConnected else {
            return
        }

        Task {
            await homeAssistant.clearDisabledValues()
        }
    }

    private var discoveryCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "Nearby Home Assistant",
                            norwegian: "Home Assistant i nærheten"
                        )
                    )
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "ATHLTH searches your local network automatically.",
                            norwegian:
                                "ATHLTH søker automatisk på lokalnettet ditt."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                Spacer()

                if homeAssistant.connectionState == .discovering {
                    ProgressView()
                } else {
                    Button {
                        homeAssistant.startDiscovery()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Pairing code",
                        norwegian: "Paringskode"
                    )
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "In Home Assistant, open Settings → Devices & services → ATHLTH → Configure. Enter the 6-digit code shown there.",
                        norwegian:
                            "I Home Assistant åpner du Innstillinger → Enheter og tjenester → ATHLTH → Konfigurer. Skriv inn den 6-sifrede koden som vises der."
                    )
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)

                TextField(
                    "000 000",
                    text: $pairingCode
                )
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .multilineTextAlignment(.center)
                .font(
                    .system(
                        size: 22,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .tracking(5)
                .onChange(of: pairingCode) { _, value in
                    let digits =
                        value.filter(\.isNumber)
                    pairingCode =
                        String(
                            digits.prefix(6)
                        )
                }
                .padding(.horizontal, 14)
                .frame(height: 52)
                .background(
                    ATHLTHTheme.canvasTop,
                    in: RoundedRectangle(
                        cornerRadius: 14,
                        style: .continuous
                    )
                )
            }

            if homeAssistant.discoveredInstances.isEmpty {
                HStack(spacing: 11) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .foregroundStyle(ATHLTHTheme.mutedText)

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Searching for _home-assistant._tcp on your network…",
                            norwegian:
                                "Søker etter _home-assistant._tcp på nettverket ditt…"
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(
                        Array(
                            homeAssistant.discoveredInstances
                                .enumerated()
                        ),
                        id: \.element.id
                    ) { index, instance in
                        Button {
                            homeAssistant.pairLocally(
                                to: instance,
                                pairingCode: pairingCode
                            )
                        } label: {
                            HStack(spacing: 13) {
                                ZStack {
                                    Circle()
                                        .fill(
                                            Color(
                                                red: 0.12,
                                                green: 0.58,
                                                blue: 0.86
                                            )
                                            .opacity(0.11)
                                        )
                                        .frame(width: 42, height: 42)

                                    Image(systemName: "house.fill")
                                        .foregroundStyle(
                                            Color(
                                                red: 0.12,
                                                green: 0.58,
                                                blue: 0.86
                                            )
                                        )
                                }

                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    Text(instance.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(
                                            ATHLTHTheme.primaryText
                                        )

                                    Text(instance.displayURL)
                                        .font(.caption)
                                        .foregroundStyle(
                                            ATHLTHTheme.mutedText
                                        )
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer()

                                VStack(
                                    alignment: .trailing,
                                    spacing: 6
                                ) {
                                    if let version = instance.version {
                                        Text(version)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(
                                                ATHLTHTheme.mutedText
                                            )
                                    }

                                    Label(
                                        ATHLTHLocalization.choose(
                                            english: "Connect",
                                            norwegian: "Koble til"
                                        ),
                                        systemImage: "link"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        Color(
                                            red: 0.12,
                                            green: 0.58,
                                            blue: 0.86
                                        ),
                                        in: Capsule()
                                    )
                                }
                            }
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        .disabled(
                            pairingCode.filter(\.isNumber).count != 6 ||
                            homeAssistant.connectionState == .pairing
                        )

                        if index <
                            homeAssistant.discoveredInstances.count - 1 {
                            Divider()
                                .padding(.leading, 55)
                        }
                    }
                }
            }

            Label(
                ATHLTHLocalization.choose(
                    english:
                        "Pair with a code on home Wi-Fi or over your active Tailscale VPN, including an HTTP Tailscale IP address.",
                    norwegian:
                        "Par med kode på hjemmenett eller via ditt aktive Tailscale-VPN, også med HTTP til en Tailscale-IP-adresse."
                ),
                systemImage: "lock.shield"
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .padding(18)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    private var manualConnectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                ATHLTHLocalization.choose(
                    english: "Enter address manually",
                    norwegian: "Skriv inn adresse manuelt"
                )
            )
            .font(.headline)
            .foregroundStyle(ATHLTHTheme.primaryText)

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "If Home Assistant is not found automatically, enter its local URL or Tailscale IP (http://100.x.x.x:8123). Use the same 6-digit pairing code.",
                    norwegian:
                        "Hvis Home Assistant ikke blir funnet automatisk, skriv inn lokaladressen eller Tailscale-IP (http://100.x.x.x:8123). Bruk den samme 6-sifrede paringskoden."
                )
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)

            TextField(
                "http://homeassistant.local:8123",
                text: $manualAddress
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                ATHLTHTheme.canvasTop,
                in: RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
            )

            if HomeAssistantConnectionStore.isTailnetHTTPAddress(manualAddress) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "HTTP is supported over the Tailscale VPN. Enable Tailscale on this iPhone before pairing.",
                        norwegian: "HTTP støttes over Tailscale-VPN. Aktiver Tailscale på denne iPhonen før parkobling."
                    ),
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }

            Button {
                homeAssistant.pairLocallyManually(
                    address: manualAddress,
                    pairingCode: pairingCode
                )
            } label: {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Pair with code",
                        norwegian: "Par med kode"
                    )
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                manualAddress.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty ||
                pairingCode.filter(\.isNumber).count != 6 ||
                homeAssistant.connectionState == .pairing
            )

            Button {
                homeAssistant.connectManually(
                    address: manualAddress
                )
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Use Home Assistant sign-in instead",
                        norwegian:
                            "Bruk Home Assistant-innlogging i stedet"
                    ),
                    systemImage:
                        "person.crop.circle.badge.checkmark"
                )
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .disabled(
                manualAddress.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty ||
                !homeAssistant.isOAuthClientConfigured
            )
        }
        .padding(18)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    private var securityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(
                ATHLTHLocalization.choose(
                    english: "How the connection works",
                    norwegian: "Slik fungerer tilkoblingen"
                ),
                systemImage: "lock.shield.fill"
            )
            .font(.headline)
            .foregroundStyle(ATHLTHTheme.primaryText)

            Text(
                ATHLTHLocalization.choose(
                    english:
                        "Home Assistant generates a one-time 6-digit code that expires after five minutes. ATHLTH exchanges it locally for a random per-device signing secret stored in iOS Keychain. The code is never used again. OAuth sign-in remains available as a fallback.",
                    norwegian:
                        "Home Assistant genererer en 6-sifret engangskode som utløper etter fem minutter. ATHLTH bytter den lokalt mot en tilfeldig signeringsnøkkel for denne enheten som lagres i iOS Keychain. Koden brukes aldri igjen. OAuth-innlogging beholdes som reserve."
                )
            )
            .font(.subheadline)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(
            ATHLTHTheme.card,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.orange.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }

    private func connectionRouteRow(
        icon: String,
        title: String,
        url: URL
    ) -> some View {
        HStack(
            alignment: .top,
            spacing: 10
        ) {
            Image(
                systemName: icon
            )
            .foregroundStyle(
                ATHLTHTheme
                    .accentDeep
            )
            .frame(
                width: 22
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(title)
                    .font(
                        .caption
                            .weight(
                                .semibold
                            )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )

                Text(
                    url.absoluteString
                )
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
                .lineLimit(1)
                .truncationMode(
                    .middle
                )
            }

            Spacer(
                minLength: 0
            )
        }
    }

    private func routeTestBadge(
        title: String,
        succeeded: Bool
    ) -> some View {
        Label(
            title,
            systemImage:
                succeeded
                ? "checkmark.circle.fill"
                : "xmark.circle.fill"
        )
        .font(
            .caption2
                .weight(.semibold)
        )
        .foregroundStyle(
            succeeded
            ? Color.green
            : Color.orange
        )
        .padding(
            .horizontal,
            9
        )
        .padding(
            .vertical,
            6
        )
        .background(
            ATHLTHTheme.canvasTop,
            in: Capsule()
        )
    }
}
