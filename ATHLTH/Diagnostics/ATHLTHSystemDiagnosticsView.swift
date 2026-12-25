import SwiftUI
import UIKit
import Darwin
import QuartzCore
import UserNotifications

struct ATHLTHSystemDiagnosticsView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore
    @EnvironmentObject private var accountService: SupabaseAccountService

    @StateObject private var scrollProbe = ATHLTHScrollProbe.shared
    @State private var testArea: ATHLTHPerformanceArea = .library
    @State private var requestHighCadence = true
    @State private var currentMemory: Double?
    @State private var runtime = ATHLTHRuntimeDiagnostics.snapshot
    @State private var didCopyReport = false

    @ObservedObject private var push = APNsPushManager.shared

    var body: some View {
        if session.signedIn && session.currentRole.canAccessControlCenter {
            diagnostics
        } else {
            ContentUnavailableView(ATHLTHLocalization.choose(english: "Access restricted", norwegian: "Begrenset tilgang"), systemImage: "lock")
        }
    }

    private var diagnostics: some View {
        List {
            Section(ATHLTHLocalization.choose(english: "Build", norwegian: "Versjon")) {
                diagnosticRow(
                    "ATHLTH",
                    value: "\(appVersion) (\(buildNumber))",
                    icon: "app.badge"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Environment", norwegian: "Miljø"),
                    value: CapabilityProbe.runningOnSimulator
                        ? "Simulator"
                        : CapabilityProbe.osDescription,
                    icon: "iphone"
                )
            }

            runtimeSection

            Section(ATHLTHLocalization.choose(english: "Performance", norwegian: "Ytelse")) {
                diagnosticRow(ATHLTHLocalization.choose(english: "Lifecycle startup work (median / p95)", norwegian: "Oppstartsarbeid (median / p95)"), value: ATHLTHPerformance.timingSummary("LifecycleStartup"), icon: "timer")
                diagnosticRow(ATHLTHLocalization.choose(english: "Startup authentication (median / p95)", norwegian: "Oppstartsautentisering (median / p95)"), value: ATHLTHPerformance.timingSummary("StartupAuthentication"), icon: "person.badge.key")
                diagnosticRow(ATHLTHLocalization.choose(english: "Local exercise catalog (median / p95)", norwegian: "Lokal øvelseskatalog (median / p95)"), value: ATHLTHPerformance.timingSummary("ExerciseLibraryStartup"), icon: "books.vertical")
                diagnosticRow(ATHLTHLocalization.choose(english: "Phone workout finalization (median / p95)", norwegian: "Øktavslutning på telefon (median / p95)"), value: ATHLTHPerformance.timingSummary("PhoneWorkoutFinish"), icon: "stopwatch")
                diagnosticRow(ATHLTHLocalization.choose(english: "Review request to appearance (median / p95)", norwegian: "Sammendragsforespørsel til visning (median / p95)"), value: ATHLTHPerformance.timingSummary("WorkoutReviewPresentation"), icon: "rectangle.on.rectangle")
                diagnosticRow(ATHLTHLocalization.choose(english: "Phone finish to visible review (median / p95)", norwegian: "Telefonavslutning til synlig sammendrag (median / p95)"), value: ATHLTHPerformance.timingSummary("PhoneFinishToReviewAppearance"), icon: "flag.checkered")
                Text(ATHLTHLocalization.choose(english: "Finish-to-review may include a sharing choice or waiting for presentation. Only observed reviews count.", norwegian: "Avslutning til sammendrag kan inkludere delingsvalg eller venting på visning. Kun observerte visninger telles.")).font(.caption)
                diagnosticRow(ATHLTHLocalization.choose(english: "Watch admission (median / p95)", norwegian: "Watch-kontroll før start (median / p95)"), value: ATHLTHPerformance.timingSummary("WatchNativeAdmission"), icon: "applewatch")
                diagnosticRow(ATHLTHLocalization.choose(english: "HealthKit Watch handoff (median / p95)", norwegian: "HealthKit-overlevering til Watch (median / p95)"), value: ATHLTHPerformance.timingSummary("WatchNativeHandoff"), icon: "arrow.right")
                diagnosticRow(ATHLTHLocalization.choose(english: "Watch start request (median / p95)", norwegian: "Watch-startforespørsel (median / p95)"), value: ATHLTHPerformance.timingSummary("WatchNativeRequest"), icon: "timer")
                Text(ATHLTHLocalization.choose(english: "Only successful native iPhone-to-Watch requests count. A HealthKit handoff does not confirm that recording has started.", norwegian: "Kun vellykkede direkte startforespørsler fra iPhone til Watch telles. HealthKit-overlevering bekrefter ikke at opptaket er startet.")).font(.caption)
                diagnosticRow(ATHLTHLocalization.choose(english: "Screen maximum", norwegian: "Skjermens maksfrekvens"), value: ATHLTHScrollProbe.screenMaximum.map { "\($0) Hz" } ?? "—", icon: "display")
                diagnosticRow(ATHLTHLocalization.choose(english: "High frame rate configuration (iPhone)", norwegian: "Høy bildefrekvens konfigurert (iPhone)"), value: booleanText(Bundle.main.object(forInfoDictionaryKey: "CADisableMinimumFrameDurationOnPhone") as? Bool), icon: "waveform.path")
                diagnosticRow(ATHLTHLocalization.choose(english: "Inbox first refresh (median / p95)", norwegian: "Innboks første oppdatering (median / p95)"), value: ATHLTHPerformance.timingSummary("InboxFirstMessageRefresh"), icon: "envelope")
                diagnosticRow(ATHLTHLocalization.choose(english: "Direct message first refresh (median / p95)", norwegian: "Samtale første oppdatering (median / p95)"), value: ATHLTHPerformance.timingSummary("DirectMessageFirstRefresh"), icon: "bubble.left")
                diagnosticRow(ATHLTHLocalization.choose(english: "Current process footprint", norwegian: "Nåværende prosessminne"), value: currentMemory.map { String(format: "%.1f MiB", $0) } ?? "—", icon: "memorychip")
                diagnosticRow(ATHLTHLocalization.choose(english: "Resource policy", norwegian: "Ressursmodus"), value: ATHLTHSystemResourcePolicy.current.title, icon: "gauge.with.dots.needle.50percent")
                diagnosticRow(ATHLTHLocalization.choose(english: "Low Power Mode", norwegian: "Strømsparing"), value: booleanText(ProcessInfo.processInfo.isLowPowerModeEnabled), icon: "battery.50")
                diagnosticRow(ATHLTHLocalization.choose(english: "Last MetricKit report", norwegian: "Siste MetricKit-rapport"), value: ATHLTHMetricDeliveryObserver.lastMetricDate?.formatted(date: .abbreviated, time: .shortened) ?? "—", icon: "chart.bar")
                if let begin = ATHLTHMetricDeliveryObserver.lastMetricStart {
                    diagnosticRow(ATHLTHLocalization.choose(english: "Reporting period begins", norwegian: "Rapportperiode fra"), value: begin.formatted(date: .abbreviated, time: .shortened), icon: "calendar")
                }
                if ATHLTHMetricDeliveryObserver.lastMetricDate != nil {
                    let version = ATHLTHMetricDeliveryObserver.lastMetricVersion ?? "—"
                    let build = ATHLTHMetricDeliveryObserver.lastMetricBuild ?? "—"
                    diagnosticRow(ATHLTHLocalization.choose(english: "Report version / build", norwegian: "Rapportens versjon / build"), value: "\(version) / \(build)", icon: "app.badge")
                    diagnosticRow(ATHLTHLocalization.choose(english: "Multiple app versions in report", norwegian: "Flere appversjoner i rapporten"), value: booleanText(ATHLTHMetricDeliveryObserver.mixedMetricVersions), icon: "square.stack")
                }
                diagnosticRow(ATHLTHLocalization.choose(english: "Peak memory (last report)", norwegian: "Toppminne (siste rapport)"), value: ATHLTHMetricDeliveryObserver.lastPeakMemoryMB.map { String(format: "%.0f MB", $0) } ?? "—", icon: "memorychip")
                diagnosticRow(ATHLTHLocalization.choose(english: "CPU time (last report)", norwegian: "CPU-tid (siste rapport)"), value: ATHLTHMetricDeliveryObserver.lastCPUSeconds.map { String(format: "%.1f s", $0) } ?? "—", icon: "cpu")
                diagnosticRow(ATHLTHLocalization.choose(english: "Last diagnostic delivery", norwegian: "Siste diagnostikk"), value: ATHLTHMetricDeliveryObserver.lastDiagnosticDate?.formatted(date: .abbreviated, time: .shortened) ?? "—", icon: "clock")
                if ATHLTHMetricDeliveryObserver.lastDiagnosticDate != nil {
                    diagnosticRow(ATHLTHLocalization.choose(english: "Crashes / hangs (last delivery)", norwegian: "Krasj / heng (siste levering)"), value: "\(ATHLTHMetricDeliveryObserver.lastCrashCount) / \(ATHLTHMetricDeliveryObserver.lastHangCount)", icon: "exclamationmark.triangle")
                }
            }

            Section(ATHLTHLocalization.choose(english: "60-second performance test", norwegian: "60 sekunders ytelsestest")) {
                Picker(ATHLTHLocalization.choose(english: "Test area", norwegian: "Testområde"), selection: $testArea) {
                    ForEach(ATHLTHPerformanceArea.allCases, id: \.self) { area in
                        Text(area.title).tag(area)
                    }
                }
                .disabled(scrollProbe.running)
                Toggle(ATHLTHLocalization.choose(english: "Request 120 Hz during scrolling (test only)", norwegian: "Be om 120 Hz under scrolling (kun test)"), isOn: $requestHighCadence)
                    .disabled(scrollProbe.running)
                Button {
                    scrollProbe.start(area: testArea, highCadence: requestHighCadence)
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Start measurement", norwegian: "Start måling"), systemImage: "speedometer")
                }
                .disabled(scrollProbe.running)
                if scrollProbe.running {
                    Button(ATHLTHLocalization.choose(english: "Stop measurement", norwegian: "Stopp måling")) {
                        scrollProbe.stop()
                    }
                }
                Text(ATHLTHLocalization.choose(english: "Select an instrumented area, start, and scroll continuously. The explicit high-rate request is active only while scrolling, including deceleration; idle uses a lower cadence. Synchronization is manually labelled. Display-link callbacks and target intervals are not rendered FPS. Compare the adaptive and high-rate-request tests. Turn off Low Power Mode and Settings > Accessibility > Motion > Limit Frame Rate.", norwegian: "Velg et instrumentert område, start og scroll sammenhengende. Høyfrekvensforespørselen brukes kun under scrolling, inkludert etterrulling; i hvile brukes lavere frekvens. Synkronisering merkes manuelt. Skjermsignaler og målintervaller er ikke faktisk rendret FPS. Sammenlign adaptiv test og høyfrekvenstest. Slå av strømsparing og Innstillinger > Tilgjengelighet > Bevegelse > Begrens bildefrekvens."))
                    .font(.caption)
                if scrollProbe.running {
                    Text(ATHLTHLocalization.choose(english: "Measuring…", norwegian: "Måler…"))
                        .font(.caption)
                }
                ForEach(scrollProbe.history) { result in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(result.area.title + " · " + result.date.formatted(date: .abbreviated, time: .shortened) + " · " + result.build)
                            .font(.caption.weight(.semibold))
                        Text(result.summary).font(.caption.monospacedDigit())
                    }
                }
                if !scrollProbe.history.isEmpty && !scrollProbe.running {
                    Button(ATHLTHLocalization.choose(english: "Clear test history", norwegian: "Tøm testhistorikk"), role: .destructive) {
                        scrollProbe.clearHistory()
                    }
                }
            }

            Section(ATHLTHLocalization.choose(english: "Account", norwegian: "Konto")) {
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Signed in", norwegian: "Innlogget"),
                    value: session.signedIn ? ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja") : ATHLTHLocalization.choose(english: "No", norwegian: "Nei"),
                    icon: "person.crop.circle"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Role", norwegian: "Rolle"),
                    value: session.currentRole.title,
                    icon: "person.badge.key"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Email", norwegian: "E-post"),
                    value: accountService.currentEmail ?? ATHLTHLocalization.choose(english: "Unavailable", norwegian: "Utilgjengelig"),
                    icon: "envelope"
                )
            }

            Section("Apple Health") {
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Authorization requested", norwegian: "Tilgang forespurt"),
                    value: health.hasRequestedAuthorization ? ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja") : ATHLTHLocalization.choose(english: "No", norwegian: "Nei"),
                    icon: "heart.fill"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Readable data", norwegian: "Lesbare data"),
                    value: health.hasReadableHealthData ? ATHLTHLocalization.choose(english: "Available", norwegian: "Tilgjengelig") : ATHLTHLocalization.choose(english: "No data yet", norwegian: "Ingen data ennå"),
                    icon: "waveform.path.ecg"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Last successful sync", norwegian: "Siste vellykkede synkronisering"),
                    value: health.lastSuccessfulRefreshAt?.formatted(
                        date: .abbreviated,
                        time: .standard
                    ) ?? ATHLTHLocalization.choose(english: "Never", norwegian: "Aldri"),
                    icon: "arrow.triangle.2.circlepath"
                )

                if let error = health.authorizationError, !error.isEmpty {
                    diagnosticError(ATHLTHLocalization.choose(english: "Health authorization", norwegian: "Helsetilgang"), detail: error)
                }

                if let error = health.backgroundSyncError, !error.isEmpty {
                    diagnosticError(ATHLTHLocalization.choose(english: "Background sync", norwegian: "Bakgrunnssynkronisering"), detail: error)
                }
            }

            Section("Apple Watch") {
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Connection", norwegian: "Tilkobling"),
                    value: watchConnection.statusText,
                    icon: "applewatch"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Paired", norwegian: "Sammenkoblet"),
                    value: booleanText(watchConnection.paired),
                    icon: "link"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Watch app", norwegian: "Klokkeapp"),
                    value: booleanText(
                        watchConnection.watchAppInstalled,
                        yes: ATHLTHLocalization.choose(english: "Installed", norwegian: "Installert"),
                        no: ATHLTHLocalization.choose(english: "Not installed", norwegian: "Ikke installert")
                    ),
                    icon: "square.stack.3d.up"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Reachable now", norwegian: "Tilgjengelig nå"),
                    value: watchConnection.reachable ? ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja") : ATHLTHLocalization.choose(english: "No", norwegian: "Nei"),
                    icon: "antenna.radiowaves.left.and.right"
                )
                diagnosticRow(
                    "WCSession",
                    value: watchConnection.activationStateText,
                    icon: "wave.3.right"
                )

                if let verified = watchConnection.lastVerifiedAt {
                    diagnosticRow(
                        ATHLTHLocalization.choose(english: "Last verified", norwegian: "Sist verifisert"),
                        value: verified.formatted(
                            date: .abbreviated,
                            time: .standard
                        ),
                        icon: "checkmark.circle"
                    )
                }

                if let error = watchConnection.connectivityError,
                   !error.isEmpty {
                    diagnosticError(ATHLTHLocalization.choose(english: "Watch connectivity", norwegian: "Klokketilkobling"), detail: error)
                }

                if let error = watchConnection.workoutLaunchError,
                   !error.isEmpty {
                    diagnosticError(ATHLTHLocalization.choose(english: "Workout launch", norwegian: "Øktoppstart"), detail: error)
                }
            }

            Section(ATHLTHLocalization.choose(english: "Notifications", norwegian: "Varsler")) {
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "iOS permission", norwegian: "iOS-tillatelse"),
                    value: notificationAuthorizationTitle,
                    icon: "bell"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "APNs backend", norwegian: "APNs-tjener"),
                    value: push.isRegisteredWithBackend
                        ? ATHLTHLocalization.choose(english: "Registered", norwegian: "Registrert")
                        : ATHLTHLocalization.choose(english: "Not registered", norwegian: "Ikke registrert"),
                    icon: "paperplane"
                )

                if let error = push.lastRegistrationError,
                   !error.isEmpty {
                    diagnosticError(ATHLTHLocalization.choose(english: "Push registration", norwegian: "Push-registrering"), detail: error)
                }
            }

            Section(ATHLTHLocalization.choose(english: "Capabilities", norwegian: "Funksjonsstøtte")) {
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "HealthKit entitlement", norwegian: "HealthKit-rettighet"),
                    value: CapabilityProbe.healthKitEntitlementConfigured
                        ? ATHLTHLocalization.choose(english: "Configured", norwegian: "Konfigurert")
                        : ATHLTHLocalization.choose(english: "Missing", norwegian: "Mangler"),
                    icon: "heart.text.square"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Background delivery", norwegian: "Bakgrunnssynkronisering"),
                    value: health.backgroundDeliveryStatus.title,
                    icon: "arrow.clockwise.icloud"
                )
                diagnosticRow(
                    ATHLTHLocalization.choose(english: "Last background sync", norwegian: "Siste bakgrunnssynk"),
                    value: health.lastSuccessfulBackgroundRefreshAt?.formatted(
                        date: .abbreviated, time: .shortened
                    ) ?? ATHLTHLocalization.choose(english: "Not recorded", norwegian: "Ikke registrert"),
                    icon: "clock"
                )
                diagnosticRow(
                    "WorkoutKit",
                    value: CapabilityProbe.workoutKitFrameworkAvailable
                        ? ATHLTHLocalization.choose(english: "Available", norwegian: "Tilgjengelig")
                        : ATHLTHLocalization.choose(english: "Unavailable", norwegian: "Utilgjengelig"),
                    icon: "figure.run"
                )
            }

            Section {
                NavigationLink {
                    ATHLTHContactSupportView(initialSubject: ATHLTHLocalization.choose(english: "Technical issue", norwegian: "Teknisk feil"),
                                             initialMessage: diagnosticReport(),
                                             initialKind: ATHLTHMetricDeliveryObserver.reportStackKind ?? "performance")
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Send technical report", norwegian: "Send teknisk rapport"), systemImage: "paperplane")
                }
                Button {
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": diagnosticReport()]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)]
                    )
                    didCopyReport = true
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Copy technical report", norwegian: "Kopier teknisk rapport"), systemImage: "doc.on.doc")
                }
                Button {
                    runtime = ATHLTHRuntimeDiagnostics.snapshot
                    currentMemory = ATHLTHScrollProbe.memoryMiB()
                    watchConnection.refreshStatus()
                    Task {
                        await notifications.refreshAuthorizationStatus()
                    }
                } label: {
                    Label(
                        ATHLTHLocalization.choose(english: "Refresh System Status", norwegian: "Oppdater systemstatus"),
                        systemImage: "arrow.clockwise"
                    )
                }

                NavigationLink {
                    CapabilityLabView()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(english: "Open Capability Tests", norwegian: "Åpne funksjonstester"),
                        systemImage: "testtube.2"
                    )
                }
            } footer: {
                Text(
                    ATHLTHLocalization.choose(english: "Connection status is read-only. Performance tests store bounded device-local aggregates, not passwords, health values or push tokens.", norwegian: "Tilkoblingsstatus er skrivebeskyttet. Ytelsestester lagrer begrensede lokale målinger, ikke passord, helseverdier eller push-tokener.")
                )
            }
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "System Diagnostics", norwegian: "Systemdiagnostikk"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(ATHLTHLocalization.choose(english: "Technical report copied", norwegian: "Teknisk rapport kopiert"), isPresented: $didCopyReport) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Paste the report into your feedback. It contains technical measurements, not account details, health readings or raw errors. The clipboard copy is local and expires after ten minutes.", norwegian: "Lim inn rapporten i tilbakemeldingen din. Den inneholder tekniske målinger, ikke kontodetaljer, helseverdier eller rå feilmeldinger. Utklippstavlen er lokal og kopien utløper etter ti minutter."))
        }
        .onChange(of: scrollProbe.running) { _, running in
            if !running { currentMemory = ATHLTHScrollProbe.memoryMiB() }
        }
        .task {
            runtime = ATHLTHRuntimeDiagnostics.snapshot
            currentMemory = ATHLTHScrollProbe.memoryMiB()
            watchConnection.refreshStatus()
            await notifications.refreshAuthorizationStatus()
        }
    }

    private var runtimeSection: some View {
        Section {
            diagnosticRow(ATHLTHLocalization.choose(english: "Memory warnings", norwegian: "Minnevarsler"),
                          value: String(runtime.memoryWarnings), icon: "memorychip")
            diagnosticRow(ATHLTHLocalization.choose(english: "History storage", norwegian: "Lagring og lesing av historikk"),
                          value: runtime.summary(.history), icon: "internaldrive")
            diagnosticRow(ATHLTHLocalization.choose(english: "Transactions ≥ 100 ms", norwegian: "Transaksjoner ≥ 100 ms"),
                          value: String(runtime.slowTransactions), icon: "hourglass")
            diagnosticRow(ATHLTHLocalization.choose(english: "Storage errors", norwegian: "Lagringsfeil"),
                          value: String(runtime.failedTransactions), icon: "exclamationmark.triangle")
            ATHLTHPendingPhoneExportsRow(owner: session.profile.userID).id(session.profile.userID)
            diagnosticRow(ATHLTHLocalization.choose(english: "Home", norwegian: "Hjem"), value: runtime.summary(.home), icon: "house")
            diagnosticRow(ATHLTHLocalization.choose(english: "Train", norwegian: "Trening"), value: runtime.summary(.train), icon: "dumbbell")
            diagnosticRow(ATHLTHLocalization.choose(english: "Insights", norwegian: "Innsikt"), value: runtime.summary(.insights), icon: "sparkles")
            diagnosticRow(ATHLTHLocalization.choose(english: "Explore", norwegian: "Utforsk"), value: runtime.summary(.explore), icon: "map")
            diagnosticRow(ATHLTHLocalization.choose(english: "Community", norwegian: "Fellesskap"), value: runtime.summary(.community), icon: "person.3")
        } header: {
            Text(ATHLTHLocalization.choose(english: "Since launch", norwegian: "Siden oppstart"))
        } footer: {
            Text(ATHLTHLocalization.choose(
                english: "Median / p95 for the last 32 samples. Tab timing ends at appearance, before all data has necessarily loaded. A dash means no sample.",
                norwegian: "Median / p95 for de siste 32 målingene. Fanetiden måles frem til visning. Innhold kan fortsatt lastes inn. En strek betyr at måling mangler."))
        }
    }

    // Construct only on explicit request. Never serialize the visible
    // diagnostic rows: those may contain account details or raw errors.
    private func diagnosticReport() -> String {
        let memory = ATHLTHScrollProbe.memoryMiB().map { String(format: "%.1f MiB", $0) } ?? "not measured"
        let screen = ATHLTHScrollProbe.screenMaximum.map { "\($0) Hz" } ?? "unknown"
        var lines = [
            "ATHLTH technical report (schema 2)",
            "App: \(appVersion) (\(buildNumber))",
            "OS: \(CapabilityProbe.osDescription)",
            "Simulator: \(CapabilityProbe.runningOnSimulator)",
            "Screen maximum: \(screen)",
            "Process footprint: \(memory)",
            "Low power mode: \(ProcessInfo.processInfo.isLowPowerModeEnabled)",
            "",
            "Local build-scoped timings (median / p95):"
        ]
        lines += ATHLTHPerformance.diagnosticTimingReport()
        lines += ATHLTHRuntimeDiagnostics.snapshot.report
        lines += [
            "Watch paired: \(watchConnection.paired), reachable: \(watchConnection.reachable)",
            "Watch connection error: \(watchConnection.connectivityError?.isEmpty == false)",
            "Watch launch error: \(watchConnection.workoutLaunchError?.isEmpty == false)",
            "Health authorization error: \(health.authorizationError?.isEmpty == false)",
            "Health sync error: \(health.backgroundSyncError?.isEmpty == false)",
            "Push registration error: \(push.lastRegistrationError?.isEmpty == false)"
        ]
        if ATHLTHMetricDeliveryObserver.lastDiagnosticDate != nil {
            lines += [
                "",
                "MetricKit last delivery (may include older builds):",
                "Crashes: \(ATHLTHMetricDeliveryObserver.lastCrashCount)",
                "Hangs: \(ATHLTHMetricDeliveryObserver.lastHangCount)"
            ]
        } else {
            lines.append("MetricKit diagnostic delivery: not received")
        }
        return lines.joined(separator: "\n")
    }

    private var appVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "—"
    }

    private var buildNumber: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String ?? "—"
    }

    private var notificationAuthorizationTitle: String {
        switch notifications.authorizationStatus {
        case .notDetermined:
            return ATHLTHLocalization.choose(english: "Not requested", norwegian: "Ikke forespurt")
        case .denied:
            return ATHLTHLocalization.choose(english: "Denied", norwegian: "Avslått")
        case .authorized:
            return ATHLTHLocalization.choose(english: "Authorized", norwegian: "Godkjent")
        case .provisional:
            return ATHLTHLocalization.choose(english: "Provisional", norwegian: "Foreløpig")
        case .ephemeral:
            return ATHLTHLocalization.choose(english: "Ephemeral", norwegian: "Midlertidig")
        @unknown default:
            return ATHLTHLocalization.choose(english: "Unknown", norwegian: "Ukjent")
        }
    }

    private func booleanText(
        _ value: Bool?,
        yes: String? = nil,
        no: String? = nil
    ) -> String {
        guard let value else { return ATHLTHLocalization.choose(english: "Unknown", norwegian: "Ukjent") }
        return value ? (yes ?? ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja")) : (no ?? ATHLTHLocalization.choose(english: "No", norwegian: "Nei"))
    }

    private func diagnosticRow(
        _ title: String,
        value: String,
        icon: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .frame(width: 24)

            Text(title)

            Spacer(minLength: 12)

            Text(value)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func diagnosticError(
        _ title: String,
        detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text(detail)
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .textSelection(.enabled)
        }
        .padding(.vertical, 3)
    }
}


enum ATHLTHPerformanceArea: String, CaseIterable, Codable {
    case home, library, training, routes, community, insights, explore, profile, inbox, synchronization

    var title: String {
        switch self {
        case .home: return ATHLTHLocalization.choose(english: "Home", norwegian: "Hjem")
        case .library: return ATHLTHLocalization.choose(english: "Library", norwegian: "Bibliotek")
        case .training: return ATHLTHLocalization.choose(english: "Training engine", norwegian: "Treningsmotor")
        case .routes: return ATHLTHLocalization.choose(english: "Maps and routes", norwegian: "Kart og ruter")
        case .community: return "Community"
        case .insights: return ATHLTHLocalization.choose(english: "Insights", norwegian: "Innsikt")
        case .explore: return ATHLTHLocalization.choose(english: "Explore", norwegian: "Utforsk")
        case .profile: return ATHLTHLocalization.choose(english: "Profile", norwegian: "Profil")
        case .inbox: return ATHLTHLocalization.choose(english: "Inbox and messages", norwegian: "Innboks og meldinger")
        case .synchronization: return ATHLTHLocalization.choose(english: "Device synchronization", norwegian: "Enhetssynkronisering")
        }
    }
}

private struct ATHLTHScrollResult: Codable, Identifiable {
    let id: UUID
    let date: Date
    let build: String
    let area: ATHLTHPerformanceArea
    let duration: Double
    let reason: String
    let screenMaximum: Int?
    let requestedHighCadence: Bool
    let cadence: Double?
    let p95: Double?
    let trackingCadence: Double?
    let trackingDuration: Double
    let baseline: Double?
    let peak: Double?
    let end: Double?
    // Optional fields preserve previously saved test results.
    var scrollCadence: Double?
    var scrollSeconds: Double?
    var scrollP95: Double?
    var scrollNear120Percent: Double?
    var scrollTargetNear120Percent: Double?
    var scrollFastestSustainedHz: Double?
    var allNear120Percent: Double?
    var highRequestApplied: Bool?

    var summary: String {
        func format(_ value: Double?) -> String { value.map { String(format: "%.1f", $0) } ?? "—" }
        let status: String
        switch reason {
        case "complete": status = ATHLTHLocalization.choose(english: "Complete", norwegian: "Fullført")
        case "background": status = ATHLTHLocalization.choose(english: "Interrupted: app inactive", norwegian: "Avbrutt: app inaktiv")
        default: status = ATHLTHLocalization.choose(english: "Stopped manually", norwegian: "Stoppet manuelt")
        }
        let mode = requestedHighCadence
            ? ATHLTHLocalization.choose(english: "High-rate request", norwegian: "Høyfrekvensforespørsel")
            : ATHLTHLocalization.choose(english: "Adaptive", norwegian: "Adaptiv")
        let screen = ATHLTHLocalization.choose(english: "Screen maximum", norwegian: "Skjermmaks")
        let all = ATHLTHLocalization.choose(english: "Display-link callbacks (all)", norwegian: "Skjermsignal (alle)")
        let touch = ATHLTHLocalization.choose(english: "Touch tracking only", norwegian: "Kun berøringssporing")
        let memory = ATHLTHLocalization.choose(english: "Sampled memory (MiB)", norwegian: "Målt minne (MiB)")
        let maximumText = screenMaximum.map { "\($0) Hz" } ?? "—"
        let cadenceText = "\(all): \(format(cadence)) Hz · p95 \(format(p95)) ms"
        let trackingText = "\(touch): \(format(trackingCadence)) Hz (\(format(trackingDuration)) s)"
        let memoryText = "\(memory): \(format(baseline)) → \(format(peak)) → \(format(end))"
        var lines = ["\(status) · \(format(duration)) s · \(mode)", "\(screen): \(maximumText)", cadenceText, trackingText, memoryText]
        if let highRequestApplied, requestedHighCadence && !highRequestApplied {
            lines.append(ATHLTHLocalization.choose(english: "High-rate request not applied (screen or resource limit)", norwegian: "Høyfrekvensforespørsel ikke brukt (skjerm- eller ressursgrense)"))
        }
        if let allNear120Percent {
            let label = ATHLTHLocalization.choose(english: "Near 120 Hz callbacks (all)", norwegian: "Skjermsignaler nær 120 Hz (alle)")
            lines.append("\(label): \(format(allNear120Percent)) %")
        }
        if let scrollSeconds, scrollSeconds > 0 {
            let label = ATHLTHLocalization.choose(english: "Active scrolling incl. deceleration", norwegian: "Aktiv scrolling inkl. etterrulling")
            let near = ATHLTHLocalization.choose(english: "Near 120 Hz callbacks / target intervals", norwegian: "Nær 120 Hz signaler / målintervaller")
            let sustained = ATHLTHLocalization.choose(english: "Best sustained callback rate (~0.5 s)", norwegian: "Beste vedvarende signalfrekvens (~0,5 s)")
            lines.append("\(label): \(format(scrollCadence)) Hz · p95 \(format(scrollP95)) ms · \(format(scrollSeconds)) s")
            lines.append("\(near): \(format(scrollNear120Percent)) % / \(format(scrollTargetNear120Percent)) %")
            lines.append("\(sustained): \(format(scrollFastestSustainedHz)) Hz")
        } else if scrollSeconds != nil {
            lines.append(ATHLTHLocalization.choose(english: "No instrumented active scrolling sampled", norwegian: "Ingen instrumentert aktiv scrolling målt"))
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
final class ATHLTHScrollProbe: NSObject, ObservableObject {
    static let shared = ATHLTHScrollProbe()
    private static weak var activeProbe: ATHLTHScrollProbe?
    private static let historyKey = "athlth.diagnostics.scrollHistory.v2"
    @Published private(set) var running = false
    @Published fileprivate var history: [ATHLTHScrollResult] = []
    private var link: CADisplayLink?
    private var deadline: Task<Void, Never>?
    private var startTime = 0.0
    private var previous = 0.0
    private var previousTracking = false
    private var lastMemoryTime = 0.0
    private var intervals: [Double] = []
    private var trackingIntervals: [Double] = []
    private var baseline: Double?
    private var peak: Double?
    private var maximum: Int?
    private var area: ATHLTHPerformanceArea = .library
    private var highCadence = false
    private var highRequestApplied = false
    private var requestingHighRate = false
    private var scrollingSources: Set<UUID> = []
    private var previousScrolling = false
    private var scrollIntervals: [Double] = []
    private var scrollTargetIntervals: [Double] = []
    private var scrollWindowDuration = 0.0
    private var scrollWindowCount = 0
    private var fastestSustained: Double?

    static func noteScrolling(area: ATHLTHPerformanceArea, source: UUID, active: Bool) {
        // Normal scrolling must not initialize diagnostics or read its history.
        activeProbe?.setScrolling(area: area, source: source, active: active)
    }

    private func setScrolling(area: ATHLTHPerformanceArea, source: UUID, active: Bool) {
        guard running, self.area == area else { return }
        if active { scrollingSources.insert(source) } else { scrollingSources.remove(source) }
        updateFrameRateRequest()
        if scrollingSources.isEmpty {
            previousScrolling = false
            scrollWindowDuration = 0
            scrollWindowCount = 0
        }
    }

    private func updateFrameRateRequest() {
        guard highCadence, let link else { return }
        let shouldRequest = !scrollingSources.isEmpty && (maximum ?? 0) >= 120 &&
            ATHLTHSystemResourcePolicy.current == .normal &&
            UIApplication.shared.applicationState == .active
        guard shouldRequest != requestingHighRate else { return }
        requestingHighRate = shouldRequest
        if shouldRequest {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            highRequestApplied = true
        } else {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 60, preferred: 30)
        }
    }

    @objc nonisolated private func resourceConditionsChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.updateFrameRateRequest() }
    }

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([ATHLTHScrollResult].self, from: data) {
            history = Array(saved.prefix(24))
        }
    }

    static var screenMaximum: Int? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive && $0.windows.contains(where: { $0.isKeyWindow }) }
            ?? scenes.first { $0.activationState == .foregroundActive }
        return scene?.screen.maximumFramesPerSecond
    }

    static func memoryMiB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }

    func clearHistory() {
        guard !running else { return }
        history = []
        UserDefaults.standard.removeObject(forKey: Self.historyKey)
    }

    func start(area: ATHLTHPerformanceArea, highCadence: Bool) {
        guard !running, UIApplication.shared.applicationState == .active else { return }
        self.area = area
        self.highCadence = highCadence
        maximum = Self.screenMaximum
        intervals.removeAll(keepingCapacity: true)
        trackingIntervals.removeAll(keepingCapacity: true)
        previous = 0
        previousTracking = false
        scrollingSources.removeAll()
        scrollIntervals.removeAll(keepingCapacity: true)
        scrollTargetIntervals.removeAll(keepingCapacity: true)
        previousScrolling = false
        scrollWindowDuration = 0
        scrollWindowCount = 0
        fastestSustained = nil
        highRequestApplied = false
        requestingHighRate = false
        startTime = CACurrentMediaTime()
        lastMemoryTime = startTime
        baseline = Self.memoryMiB()
        peak = baseline
        running = true
        Self.activeProbe = self
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)), name: UIApplication.willResignActiveNotification, object: nil)
        let displayLink = CADisplayLink(target: self, selector: #selector(tick(_:)))
        if highCadence {
            // Start quietly; phase changes alone request the higher cadence.
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 60, preferred: 30)
            NotificationCenter.default.addObserver(self, selector: #selector(resourceConditionsChanged(_:)), name: .NSProcessInfoPowerStateDidChange, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(resourceConditionsChanged(_:)), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        }
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.finish(reason: UIApplication.shared.applicationState == .active ? "complete" : "background")
        }
    }

    func stop() { finish(reason: "manual") }

    @objc private func interrupted(_ notification: Notification) { finish(reason: "background") }

    @objc private func tick(_ sender: CADisplayLink) {
        guard running else { return }
        let now = CACurrentMediaTime()
        guard UIApplication.shared.applicationState == .active else {
            finish(reason: "background")
            return
        }
        let tracking = RunLoop.current.currentMode == .tracking
        let scrolling = !scrollingSources.isEmpty
        // Callback arrival intervals expose main-thread stalls; the target
        // interval is the system's scheduling hint, not a rendered frame.
        if previous > 0 && now > previous && intervals.count < 14_400 {
            let interval = now - previous
            intervals.append(interval)
            if tracking && previousTracking { trackingIntervals.append(interval) }
            if scrolling && previousScrolling {
                scrollIntervals.append(interval)
                let target = sender.targetTimestamp - sender.timestamp
                if target.isFinite && target > 0 { scrollTargetIntervals.append(target) }
                scrollWindowDuration += interval
                scrollWindowCount += 1
                if scrollWindowDuration >= 0.5 {
                    let hz = Double(scrollWindowCount) / scrollWindowDuration
                    fastestSustained = max(fastestSustained ?? hz, hz)
                    scrollWindowDuration = 0
                    scrollWindowCount = 0
                }
            }
        }
        previous = now
        previousTracking = tracking
        previousScrolling = scrolling
        if now - lastMemoryTime >= 1 {
            lastMemoryTime = now
            if let memory = Self.memoryMiB() { peak = max(peak ?? memory, memory) }
        }
        if now - startTime >= 60 { finish(reason: "complete") }
    }

    private func finish(reason: String) {
        guard running else { return }
        let duration = CACurrentMediaTime() - startTime
        link?.invalidate()
        link = nil
        deadline?.cancel()
        deadline = nil
        NotificationCenter.default.removeObserver(self, name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.removeObserver(self, name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        let end = Self.memoryMiB()
        if let end { peak = max(peak ?? end, end) }
        func cadence(_ values: [Double]) -> Double? {
            let seconds = values.reduce(0, +)
            return seconds > 0 ? Double(values.count) / seconds : nil
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        var result = ATHLTHScrollResult(id: UUID(), date: Date(), build: version + " (" + build + ")",
            area: area, duration: duration, reason: reason, screenMaximum: maximum,
            requestedHighCadence: highCadence, cadence: cadence(intervals),
            p95: ATHLTHPerformance.statistics(intervals).map { $0.p95 * 1_000 },
            trackingCadence: cadence(trackingIntervals), trackingDuration: trackingIntervals.reduce(0, +),
            baseline: baseline, peak: peak, end: end)
        result.scrollCadence = cadence(scrollIntervals)
        result.scrollSeconds = scrollIntervals.reduce(0, +)
        result.scrollP95 = ATHLTHPerformance.statistics(scrollIntervals).map { $0.p95 * 1_000 }
        result.scrollNear120Percent = ATHLTHRefreshCadenceStatistics.near120Percent(scrollIntervals)
        result.scrollTargetNear120Percent = ATHLTHRefreshCadenceStatistics.near120Percent(scrollTargetIntervals)
        result.scrollFastestSustainedHz = fastestSustained
        result.allNear120Percent = ATHLTHRefreshCadenceStatistics.near120Percent(intervals)
        result.highRequestApplied = highRequestApplied
        history = Array(([result] + history).prefix(24))
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
        intervals.removeAll(keepingCapacity: false)
        trackingIntervals.removeAll(keepingCapacity: false)
        scrollIntervals.removeAll(keepingCapacity: false)
        scrollTargetIntervals.removeAll(keepingCapacity: false)
        scrollingSources.removeAll()
        Self.activeProbe = nil
        running = false
    }
}


/// Only phase transitions are observed; no per-frame SwiftUI state changes.
private struct ATHLTHScrollPhaseProbeModifier: ViewModifier {
    let area: ATHLTHPerformanceArea?
    @State private var source = UUID()
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        if let area {
            content
                .onScrollPhaseChange { _, phase in
                    let active = phase == .interacting || phase == .decelerating || phase == .animating
                    ATHLTHOptionalScrollWork.setScrolling(source: source, active: active)
                    ATHLTHScrollProbe.noteScrolling(area: area, source: source, active: active)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active { clearPhase(area) }
                }
                .onDisappear { clearPhase(area) }
        } else {
            content
        }
    }

    private func clearPhase(_ area: ATHLTHPerformanceArea) {
        ATHLTHOptionalScrollWork.setScrolling(source: source, active: false)
        ATHLTHScrollProbe.noteScrolling(area: area, source: source, active: false)
    }
}

extension View {
    func athlthScrollPhaseProbe(_ area: ATHLTHPerformanceArea?) -> some View {
        modifier(ATHLTHScrollPhaseProbeModifier(area: area))
    }
}

enum ATHLTHRefreshCadenceStatistics {
    /// A callback interval within 7.5–9.5 ms is near the 120 Hz budget.
    /// This is a tolerance band, not an assertion about physical scanout.
    static func near120Percent(_ intervals: [Double]) -> Double? {
        let valid = intervals.filter { $0.isFinite && $0 > 0 }
        guard !valid.isEmpty else { return nil }
        return Double(valid.filter { (0.0075...0.0095).contains($0) }.count) * 100 / Double(valid.count)
    }
}

// Keep live workout publishing isolated from the large diagnostics list.
private struct ATHLTHPendingPhoneExportsRow: View {
    let owner: UUID
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @State private var count: Int?

    var body: some View {
        LabeledContent(ATHLTHLocalization.choose(english: "Phone workouts awaiting Apple Health",
                                                norwegian: "Telefonøkter som venter på Apple Health"),
                       value: count.map { String($0) } ?? "—")
            .task(id: phone.historyRevision) {
                count = phone.pendingHealthExports(owner: owner)
            }
    }
}
