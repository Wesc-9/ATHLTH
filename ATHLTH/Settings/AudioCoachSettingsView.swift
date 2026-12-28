import AVFoundation
import SwiftUI
import Combine

@MainActor
final class ATHLTHAudioCoachPreviewSpeaker:
    NSObject,
    AVSpeechSynthesizerDelegate,
    ObservableObject
{
    static let shared =
        ATHLTHAudioCoachPreviewSpeaker()

    private let synthesizer =
        AVSpeechSynthesizer()
    private let audioOwner = "audio-coach-preview-\(UUID().uuidString)"
    private var restorationWatchdog: Task<Void, Never>?
    private var activeUtteranceID: ObjectIdentifier?
    private var interruptionObserver: AnyCancellable?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentVoiceIdentifier: String?

    private override init() {
        super.init()
        synthesizer.delegate = self
        interruptionObserver = NotificationCenter.default.publisher(
            for: AVAudioSession.interruptionNotification
        ).sink { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor [weak self] in self?.stop() }
        }
    }

    func speak(
        language: WatchAudioCoachLanguage,
        voiceIdentifier: String?,
        speechRate: Double,
        speechVolume: Double,
        duckOtherAudio: Bool,
        speechStyle: ATHLTHCoachSpeechStyle,
        sampleText: String? = nil,
        muteOtherAudio: Bool = false
    ) {
        stop()
        do {
            try ATHLTHSpokenAudioSession.activate(
                duckOtherAudio: duckOtherAudio, muteOtherAudio: muteOtherAudio, owner: audioOwner
            )
        } catch { return }

        let useNorwegian: Bool
        switch language {
        case .norwegian:
            useNorwegian = true
        case .english:
            useNorwegian = false
        case .system:
            let code =
                Locale.autoupdatingCurrent
                    .language
                    .languageCode?
                    .identifier
                    .lowercased()
            useNorwegian =
                code == "nb" ||
                code == "nn" ||
                code == "no"
        }

        // Sample data only: preview exactly how the chosen wording
        // sounds without reading personal HealthKit workout measurements.
        let sample: String
        if speechStyle == .motivating {
            sample = useNorwegian
                ? "Du er godt i gang. Hold en jevn rytme."
                : "You're making progress. Keep a steady rhythm."
        } else {
            sample = useNorwegian
                ? "Du har løpt to kilometer på tolv minutter."
                : "You've run two kilometers in twelve minutes."
        }
        let preview = speechStyle.render(
            sampleText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? String((sampleText ?? sample).prefix(350))
                : sample,
            language: language,
            priority: .routineCoach,
            eventKind: .routineMilestone
        )
        speakLocally(
            preview,
            language: language,
            voiceIdentifier: voiceIdentifier,
            speechRate: speechRate,
            speechVolume: speechVolume
        )
    }

    private func speakLocally(
        _ preview: String,
        language: WatchAudioCoachLanguage,
        voiceIdentifier: String?,
        speechRate: Double,
        speechVolume: Double
    ) {
        let utterance = ATHLTHCoachPreferredSystemVoice.utterance(
            preview, selectedIdentifier: voiceIdentifier, language: language,
            rate: Float(speechRate), volume: Float(speechVolume)
        )
        activeUtteranceID = ObjectIdentifier(utterance)
        currentVoiceIdentifier = voiceIdentifier
        isPlaying = true
        synthesizer.speak(utterance)
        restorationWatchdog = Task { @MainActor [weak self] in
            let seconds = max(12, min(40, Double(preview.count) / 8 + 10))
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.stop()
        }
    }

    func stop() {
        activeUtteranceID = nil
        restorationWatchdog?.cancel()
        restorationWatchdog = nil
        isPlaying = false
        currentVoiceIdentifier = nil
        synthesizer.stopSpeaking(at: .immediate)
        ATHLTHSpokenAudioSession.deactivate(owner: audioOwner)
    }

    private func finish(_ identity: ObjectIdentifier) {
        guard activeUtteranceID == identity else { return }
        stop()
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        let identity = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finish(identity) }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        let identity = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finish(identity) }
    }
}

struct ATHLTHAudioCoachSettingsView: View {
    @EnvironmentObject private var settings: AppSettingsStore

    var body: some View {
        ATHLTHSettingsScreen(title: "Audio Coach",
                             subtitle: ATHLTHLocalization.choose(
                                english: "Your voice guidance for each workout type.",
                                norwegian: "Din stemmeveiledning for hver treningsform.")) {
            ATHLTHSettingsGroup(title: ATHLTHLocalization.choose(english: "Standard templates", norwegian: "Standardmaler")) {
                PremiumSettingsCard {
                    ForEach(ATHLTHCoachStandardActivity.allCases) { activity in
                        if activity != .running { SettingsDivider() }
                        NavigationLink {
                            ATHLTHAudioCoachGlobalEditorView(standardActivity: activity)
                                .navigationTitle("Audio Coach" + " · " + activity.title)
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            PremiumSettingsRow(icon: activity.symbol,
                                iconTint: ATHLTHInsightsStyle.accent,
                                iconBackground: ATHLTHInsightsStyle.accent.opacity(0.12),
                                title: activity.title,
                                subtitle: settings.activityStandard(activity).enabled
                                    ? ATHLTHLocalization.choose(english: "On", norwegian: "På")
                                    : ATHLTHLocalization.choose(english: "Off", norwegian: "Av")) {
                                Image(systemName: "chevron.right").foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            ATHLTHSettingsGroup(title: ATHLTHLocalization.choose(english: "Preferred coach", norwegian: "Foretrukket coach")) {
                PremiumSettingsCard {
                    ForEach([ATHLTHCoachStandardActivity.running, .walking, .strength]) { activity in
                        if activity != .running { SettingsDivider() }
                        HStack {
                            Label(activity.title, systemImage: activity.symbol)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            Picker(activity.title, selection: Binding(
                                get: { settings.preferredAudioCoachProfile(activity)?.id.uuidString ?? "" },
                                set: { settings.audioCoachPreferredProfileIDs[activity.rawValue] = $0.isEmpty ? nil : $0 }
                            )) {
                                Text("Standard").tag("")
                                ForEach(settings.audioCoachProfiles) { profile in
                                    Text(profile.name).tag(profile.id.uuidString)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            Text(settings.audioCoachProfiles.isEmpty
                ? ATHLTHLocalization.choose(
                    english: "Save your own template in the editor to choose it here.",
                    norwegian: "Lagre en egen mal i editoren for å kunne velge den her.")
                : ATHLTHLocalization.choose(
                    english: "Used instead of Standard when you start this kind of workout. A coach you pick for one workout is kept.",
                    norwegian: "Brukes i stedet for Standard når du starter denne treningstypen. Velger du en coach for én økt, blir den stående."))
                .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            Text(ATHLTHLocalization.choose(
                english: "Choose or create personal templates using the template button in the same editor. Saved workouts keep their own settings.",
                norwegian: "Velg eller opprett egne maler med malknappen i samme editor. Lagrede økter beholder egne innstillinger."
            )).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
    }
}

/// Installed high-quality narrators are selectable; known download suggestions
/// only show system installation guidance and never pretend to be playable.
struct ATHLTHCoachVoiceChoices: View {
    @Binding var selectedIdentifier: String?
    @Environment(\.scenePhase) private var scenePhase
    @State private var voices: [ATHLTHCoachVoiceDescriptor] = []
    @ObservedObject private var preview = ATHLTHAudioCoachPreviewSpeaker.shared
    @State private var showingVoiceDownloadHelp = false
    let language: WatchAudioCoachLanguage
    let speechRate: Double
    let speechVolume: Double
    let duckOtherAudio: Bool
    let speechStyle: ATHLTHCoachSpeechStyle
    var muteOtherAudio = false

    private func refreshVoices() {
        let code: String
        switch language {
        case .norwegian: code = "nb"
        case .english: code = "en"
        case .system:
            code = ATHLTHCoachPreferredSystemVoice.languageCode(.system)
        }

        let installed = AVSpeechSynthesisVoice.speechVoices().map {
            ATHLTHCoachVoiceDescriptor(
                id: $0.identifier,
                name: $0.name,
                language: $0.language,
                qualityRank: $0.quality.rawValue
            )
        }
        voices = ATHLTHCoachVoiceCatalog.featured(
            from: installed,
            languageCode: code,
            selectedIdentifier: selectedIdentifier
        )
    }

    private var automaticVoiceDescription: String {
        if let selectedIdentifier, !voices.contains(where: { $0.id == selectedIdentifier }) {
            return ATHLTHLocalization.choose(
                english: "Selected voice unavailable on this device · Using automatic",
                norwegian: "Valgt stemme mangler på denne enheten · Bruker automatisk"
            )
        }
        return ATHLTHLocalization.choose(
            english: "Best installed voice", norwegian: "Beste installerte stemme"
        )
    }

    private var usesNorwegianVoices: Bool {
        switch language {
        case .norwegian: return true
        case .english: return false
        case .system:
            return ["nb", "nn", "no"].contains(
                Locale.autoupdatingCurrent.language.languageCode?.identifier.lowercased() ?? ""
            )
        }
    }

    /// iOS does not list downloadable voices, so this is only known for
    /// Norwegian, where the voices are Henrik and Nora.
    private var allKnownVoicesInstalled: Bool {
        usesNorwegianVoices && missingNorwegianVoices.isEmpty
    }

    private var missingNorwegianVoices: [String] {
        guard usesNorwegianVoices else { return [] }
        return ["Henrik", "Nora"].filter { name in
            !voices.contains { $0.name.localizedCaseInsensitiveContains(name) }
        }
    }

    /// Migrate retired provider selections and obsolete local voices to Automatic.
    private func removeObsoleteLocalSelection() {
        guard let identifier = selectedIdentifier else { return }
        if identifier.hasPrefix("azure:") {
            selectedIdentifier = nil
            return
        }
        guard
              let installed = AVSpeechSynthesisVoice(identifier: identifier),
              installed.quality.rawValue < 2 ||
                  ATHLTHCoachVoiceCatalog.isNovelty(name: installed.name) ||
                  !ATHLTHCoachVoiceCatalog.matchesLanguage(installed.language,
                      code: ATHLTHCoachPreferredSystemVoice.languageCode(language))
        else { return }
        selectedIdentifier = nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(ATHLTHLocalization.choose(
                english: "APPLE VOICES", norwegian: "APPLE-STEMMER"
            ))
            .font(.caption2.weight(.bold))
            .tracking(1.3)
            .foregroundStyle(ATHLTHPlanDesign.accentInk)

            ATHLTHCoachVoiceRow(
                title: ATHLTHLocalization.choose(
                    english: "Automatic", norwegian: "Automatisk"
                ),
                subtitle: automaticVoiceDescription,
                selected: selectedIdentifier == nil || !voices.contains { $0.id == selectedIdentifier },
                locked: false,
                busy: preview.isPlaying && preview.currentVoiceIdentifier == nil,
                onSelect: { selectedIdentifier = nil },
                onPreview: {
                    if preview.isPlaying && preview.currentVoiceIdentifier == nil { preview.stop(); return }
                    preview.speak(
                        language: language,
                        voiceIdentifier: nil,
                        speechRate: speechRate,
                        speechVolume: speechVolume,
                        duckOtherAudio: duckOtherAudio,
                        speechStyle: speechStyle, muteOtherAudio: muteOtherAudio
                    )
                }
            )
            .accessibilityIdentifier("athlth-coach-voice-automatic")

            ForEach(voices) { voice in
                ATHLTHCoachVoiceRow(
                    title: voice.name,
                    subtitle: voice.qualityRank >= 3
                        ? "Premium"
                        : ATHLTHLocalization.choose(
                            english: "Enhanced", norwegian: "Forbedret"
                        ),
                    selected: selectedIdentifier == voice.id,
                    locked: false,
                    busy: preview.isPlaying && preview.currentVoiceIdentifier == voice.id,
                    onSelect: { selectedIdentifier = voice.id },
                    onPreview: {
                        if preview.isPlaying && preview.currentVoiceIdentifier == voice.id { preview.stop(); return }
                        preview.speak(
                            language: language,
                            voiceIdentifier: voice.id,
                            speechRate: speechRate,
                            speechVolume: speechVolume,
                            duckOtherAudio: duckOtherAudio,
                            speechStyle: speechStyle, muteOtherAudio: muteOtherAudio
                        )
                    }
                )
                .accessibilityIdentifier("athlth-coach-voice-apple")
            }

            ForEach(missingNorwegianVoices, id: \.self) { name in
                Button {
                    showingVoiceDownloadHelp = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.wave.2")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name).font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Text(ATHLTHLocalization.choose(
                                english: "Enhanced · Not installed", norwegian: "Forbedret · Ikke installert"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer()
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.title3)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .padding(12)
                    .frame(minHeight: 52)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14).strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Shows system installation instructions", norwegian: "Viser hvordan stemmen installeres i telefoninnstillingene"
                ))
            }

            if !allKnownVoicesInstalled {
                Button {
                    showingVoiceDownloadHelp = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Download more Apple voices",
                                norwegian: "Last ned flere Apple-stemmer"
                            ))
                            .font(.subheadline.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "Install in system Settings · Free",
                                norwegian: "Installer i telefoninnstillingene · Gratis"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-coach-download-apple-voices")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert(
            ATHLTHLocalization.choose(english: "Install Apple voices", norwegian: "Installer Apple-stemmer"),
            isPresented: $showingVoiceDownloadHelp
        ) {
            Button(ATHLTHLocalization.choose(english: "OK", norwegian: "OK"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Open Settings → Accessibility → Read & Speak (or Spoken Content) → Voices. Choose your language and download an Enhanced or Premium voice. Return to ATHLTH to select and preview it. Apple requires downloads in system Settings.",
                norwegian: "Åpne Innstillinger → Tilgjengelighet → Les og snakk (eller Opplest innhold) → Stemmer. Velg språk og last ned en forbedret stemme eller Premium-stemme. For norsk kan du se etter Henrik og Nora. Gå tilbake til ATHLTH for å velge og lytte. Apple krever nedlasting i systeminnstillingene."
            ))
        }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            refreshVoices()
        }
        .onAppear { removeObsoleteLocalSelection(); refreshVoices() }
        .onChange(of: selectedIdentifier) { _, _ in refreshVoices() }
        .onChange(of: language) { _, _ in preview.stop(); refreshVoices() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshVoices() }
            else { preview.stop() }
        }
        .onDisappear { preview.stop() }
    }
}

/// Shared row for Apple and future voice providers.
/// Selection and preview share the same hit sizes and colors.
struct ATHLTHCoachVoiceRow: View {
    let title: String
    let subtitle: String
    let selected: Bool
    let locked: Bool
    let busy: Bool
    let onSelect: () -> Void
    let onPreview: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Button(action: onSelect) {
                HStack(spacing: 11) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(locked)
            .accessibilityAddTraits(selected ? .isSelected : [])

            if locked {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 36, height: 40)
            } else {
                Button(action: onPreview) {
                    Group {
                        if busy {
                            Image(systemName: "stop.circle.fill")
                                .font(.title2)
                        } else {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    busy ? ATHLTHLocalization.choose(english: "Stop preview", norwegian: "Stopp forhåndslytting")
                         : ATHLTHLocalization.choose(english: "Preview " + title, norwegian: "Forhåndslytt på " + title)
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 66)
        .background(
            selected ? ATHLTHPlanDesign.selectedSurface : ATHLTHPlanDesign.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(ATHLTHPlanDesign.warmDivider, lineWidth: 1)
        }
        .opacity(locked ? 0.55 : 1)
    }
}
