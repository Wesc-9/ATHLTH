import CryptoKit
import Foundation

/// Local demonstration clips remain private on this device. Studio videos
/// are never uploaded or described as AI-generated training instructions.
enum ExerciseStudioVideoStorage {
    static let maximumBytes: Int = 120 * 1024 * 1024
    private static let formats: Set<String> = ["mp4", "mov", "m4v"]

    private static var directory: URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first?
            .appendingPathComponent("ATHLTH", isDirectory: true)
            .appendingPathComponent("ExerciseLibrary", isDirectory: true)
            .appendingPathComponent("CustomMedia", isDirectory: true)
    }

    static func importVideo(from source: URL) throws -> URL {
        let ext = source.pathExtension.lowercased()
        guard formats.contains(ext) else {
            throw ExerciseStudioVideoError.unsupportedFormat
        }
        guard let directory else { throw ExerciseStudioVideoError.storageUnavailable }
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > maximumBytes { throw ExerciseStudioVideoError.fileTooLarge }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(
            "exercise-video-" + UUID().uuidString
        ).appendingPathExtension(ext)
        do {
            try FileManager.default.copyItem(at: source, to: destination)
            let copiedSize = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard copiedSize > 0 && copiedSize <= maximumBytes else {
                throw copiedSize > maximumBytes
                    ? ExerciseStudioVideoError.fileTooLarge
                    : ExerciseStudioVideoError.invalidVideo
            }
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    /// Never delete media outside ATHLTH's own video namespace.
    static func discardOwnedVideo(_ url: URL?) {
        guard let url, url.isFileURL, let directory,
              url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL,
              url.lastPathComponent.hasPrefix("exercise-video-"),
              formats.contains(url.pathExtension.lowercased()) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

enum ExerciseStudioVideoError: LocalizedError {
    case unsupportedFormat
    case fileTooLarge
    case invalidVideo
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return ATHLTHLocalization.choose(
                english: "Choose an MP4, MOV or M4V video.",
                norwegian: "Velg en MP4-, MOV- eller M4V-video."
            )
        case .fileTooLarge:
            return ATHLTHLocalization.choose(
                english: "Maximum video size is 120 MB.",
                norwegian: "Videoen kan ikke være større enn 120 MB."
            )
        case .invalidVideo:
            return ATHLTHLocalization.choose(
                english: "The selected video is empty or invalid.",
                norwegian: "Den valgte videoen er tom eller ugyldig."
            )
        case .storageUnavailable:
            return ATHLTHLocalization.choose(
                english: "Video storage is unavailable.",
                norwegian: "Videolagring er ikke tilgjengelig."
            )
        }
    }
}

enum ExerciseMuscleGroup: String, CaseIterable, Identifiable, Hashable {
    case chest = "Chest"
    case back = "Back"
    case shoulders = "Shoulders"
    case biceps = "Biceps"
    case triceps = "Triceps"
    case forearms = "Forearms"
    case core = "Core"
    case glutes = "Glutes"
    case quads = "Quads"
    case hamstrings = "Hamstrings"
    case calves = "Calves"

    var id: String { rawValue }

    /// Shared muscle glyphs for Exercise Studio, library filters and
    /// exercise cards. Choose the movement emphasizing each muscle,
    /// never a generic hand icon for forearms.
    var iconName: String {
        switch self {
        case .chest: return "figure.strengthtraining.traditional"
        case .back: return "figure.rower"
        case .shoulders: return "figure.boxing"
        case .biceps: return "figure.strengthtraining.functional"
        case .triceps: return "figure.pushups"
        case .forearms: return "figure.climbing"
        case .core: return "figure.core.training"
        case .glutes: return "figure.hiking"
        case .quads: return "figure.stairs"
        case .hamstrings: return "figure.flexibility"
        case .calves: return "figure.run"
        }
    }

    var title: String {
        switch self {
        case .chest:
            return ATHLTHLocalization.choose(
                english: "Chest",
                norwegian: "Bryst"
            )
        case .back:
            return ATHLTHLocalization.choose(
                english: "Back",
                norwegian: "Rygg"
            )
        case .shoulders:
            return ATHLTHLocalization.choose(
                english: "Shoulders",
                norwegian: "Skuldre"
            )
        case .biceps:
            return "Biceps"
        case .triceps:
            return "Triceps"
        case .forearms:
            return ATHLTHLocalization.choose(
                english: "Forearms",
                norwegian: "Underarmer"
            )
        case .core:
            return ATHLTHLocalization.choose(
                english: "Core",
                norwegian: "Kjerne"
            )
        case .glutes:
            return ATHLTHLocalization.choose(
                english: "Glutes",
                norwegian: "Setemuskler"
            )
        case .quads:
            return ATHLTHLocalization.choose(
                english: "Quads",
                norwegian: "Forside lår"
            )
        case .hamstrings:
            return ATHLTHLocalization.choose(
                english: "Hamstrings",
                norwegian: "Bakside lår"
            )
        case .calves:
            return ATHLTHLocalization.choose(
                english: "Calves",
                norwegian: "Legger"
            )
        }
    }
}

@MainActor
final class ExerciseLibraryStore: ObservableObject {
    @Published private(set) var athlthCatalogExercises:
        [ExerciseLibraryEntry] =
            ExerciseLibraryStore.nativeATHLTHExercises +
            ExerciseLibraryStore.fallbackATHLTHExercises +
            ExerciseLibraryStore.historicalCoreExercises
    @Published private(set) var repDBExercises: [ExerciseLibraryEntry] = []
    @Published private(set) var repDBExpectedCount: Int?
    @Published private(set) var customExercises: [ExerciseLibraryEntry] = []
    @Published private(set) var isLoading = false
    @Published private(set) var lastUpdated: Date?
    @Published var errorMessage: String?

    // RepDB is a published, downloadable data snapshot rather than a live exercise API.
    // Keep a persisted local copy so existing users can train during an outage.
    private let datasetURL = URL(string: "https://exercise-dataset.com/exercises.json")!
    private let imageBaseURL = URL(string: "https://exercise-dataset.com/")!

    /// Full catalog and images packaged into the app at release build time.
    /// Users can browse every shipped exercise on the very first offline launch.
    private static var bundledRepDBRoot: URL? {
        Bundle.main.url(forResource: "RepDBOffline", withExtension: "bundle")
    }

    // The licensed dataset is public and immutable within a revision.
    // Temporary workout binders must not repeat disk reads, decoding and
    // thousands of bundled image checks. Never share account-owned entries.
    private struct PublicSnapshot {
        let entries: [ExerciseLibraryEntry]
        let expectedCount: Int?
        let updated: Date?
    }
    private static var sharedPublicSnapshot: PublicSnapshot?

    private func publishPublicSnapshot() {
        guard !repDBExercises.isEmpty else { return }
        Self.sharedPublicSnapshot = PublicSnapshot(
            entries: repDBExercises, expectedCount: repDBExpectedCount, updated: lastUpdated
        )
    }

    private var accountID: UUID?
    private(set) var catalogRevision = 0
    private var cachedAllExercises: [ExerciseLibraryEntry]?
    private var cachedEntriesByID: [UUID: ExerciseLibraryEntry]?
    private var cachedEntriesByCanonicalName: [String: ExerciseLibraryEntry]?
    private var canonicalLookupLocale: String?
    private struct LiveArtworkKey: Equatable {
        let name: String
        let imageURL: URL?
        let locale: String
    }
    // Legacy snapshots without an ID can still display their existing
    // artwork/instructions without scanning the catalog on every live tick.
    private struct WorkoutArtworkKey: Equatable {
        let kind: WorkoutTemplateBlockKind
        let norwegian: Bool
        let locale: String
        let id: UUID?
        let slug: String?
        let title: String
        let snapshot: ExerciseSnapshot?
    }
    private let workoutArtworkMemo = ATHLTHBoundedProjectionMemo<WorkoutArtworkKey, ExerciseLibraryEntry?>(capacity: 128)

    private let liveArtworkMemo = ATHLTHBoundedProjectionMemo<LiveArtworkKey, ExerciseLibraryEntry?>(capacity: 12)
    private var displayNameRevision = -1
    private var cachedSelectableExercises: [ExerciseLibraryEntry]?
    private var cachedEquipmentKeys: [UUID: [String]] = [:]
    private var cachedPrimaryFilters: [UUID: Set<String>] = [:]
    private var cachedBodyParts: [String]?
    private var cachedEquipmentOptions: [String]?
    private var cachedBrowseEquipmentOptions: [String]?

    private struct SearchRequest: Equatable {
        let query: String
        let bodyPart: String?
        let equipment: String?
    }
    private var cachedSearchText: [UUID: String] = [:]
    // The translated name is stable until the translation revision changes.
    // Cache it once instead of re-normalizing it for every typed character.
    private var cachedTranslatedSearchNames: [UUID: String] = [:]
    // Alphabet keys are resolved once per catalog/translation revision,
    // rather than inside SwiftUI body on every unrelated state update.
    private var cachedAlphabetSortKeys: [UUID: String] = [:]
    private var lastSearchRequest: SearchRequest?
    private var lastSearchTranslationRevision = -1
    private var lastSearchLanguageIsNorwegian: Bool?
    private var lastSearchResults: [ExerciseLibraryEntry] = []
    private let searchMemo = ATHLTHBoundedProjectionMemo<SearchRequest, [ExerciseLibraryEntry]>(capacity: 12)
    private var orderedSelectable: [ExerciseLibraryEntry]?
    private var alphabetTranslationRevision = -1

    // The user may change the app language without changing the translation
    // dataset revision. Cached display names and result order must follow.
    private func synchronizeSearchLanguage() {
        let isNorwegian = ATHLTHLocalization.isNorwegian
        guard lastSearchLanguageIsNorwegian != isNorwegian else { return }
        lastSearchLanguageIsNorwegian = isNorwegian
        cachedAlphabetSortKeys = [:]
        cachedTranslatedSearchNames = [:]
        lastSearchRequest = nil
        lastSearchResults = []
        orderedSelectable = nil
        searchMemo.clear()
    }

    private func synchronizeAlphabetTranslation() {
        let revision = NorwegianExerciseAutoTranslation.shared.revision
        guard alphabetTranslationRevision != revision else { return }
        alphabetTranslationRevision = revision
        cachedAlphabetSortKeys = [:]
        cachedTranslatedSearchNames = [:]
        orderedSelectable = nil
        searchMemo.clear()
        lastSearchRequest = nil
    }

    init() {
        let signpost = ATHLTHPerformance.begin("ExerciseLibraryStartup")
        let started = ProcessInfo.processInfo.systemUptime
        defer {
            ATHLTHPerformance.end("ExerciseLibraryStartup", id: signpost)
            ATHLTHPerformance.recordDuration("ExerciseLibraryStartup", since: started)
        }
        // Prefer a valid persisted snapshot; fall back to the bundled offline catalog.
        // This avoids decoding the same large exercise dataset twice at startup.
        if let shared = Self.sharedPublicSnapshot {
            repDBExercises = shared.entries
            repDBExpectedCount = shared.expectedCount
            lastUpdated = shared.updated
        } else {
            loadCachedRepDB()
            if repDBExercises.isEmpty { loadBundledRepDB() }
            publishPublicSnapshot()
        }
    }

    func switchAccount(_ userID: UUID?) {
        guard accountID != userID else { return }
        accountID = userID
        customExercises = []
        invalidateDerivedCaches()
        guard userID != nil else { return }
        loadCustomExercises()
    }

    func localizedBodyPartTitle(
        _ value: String
    ) -> String {
        let normalized =
            value
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .lowercased()

        let norwegian: String
        switch normalized {
        case "back":
            norwegian = "Rygg"
        case "chest":
            norwegian = "Bryst"
        case "core":
            norwegian = "Mage og kjerne"
        case "legs":
            norwegian = "Lår"
        case "adductors", "inner thigh":
            norwegian = "Innsiden av lårene"
        case "hip flexors":
            norwegian = "Hoftebøyere"
        case "lower back", "erector spinae":
            norwegian = "Nedre rygg"
        case "forearms", "lower arms":
            norwegian = "Underarmer"
        case "full body":
            norwegian = "Hele kroppen"
        case "lower legs", "calves":
            norwegian = "Legger"
        case "quads", "quadriceps":
            norwegian = "Forside lår"
        case "shoulders":
            norwegian = "Skuldre"
        case "upper arms":
            norwegian = "Overarmer"
        case "upper legs":
            norwegian = "Lår"
        case "biceps":
            norwegian = "Biceps"
        case "triceps":
            norwegian = "Triceps"
        case "glutes":
            norwegian = "Sete"
        case "hamstrings":
            norwegian = "Bakside lår"
        case "neck":
            norwegian = "Nakke"
        case "cardio":
            norwegian = "Kondisjon"
        default:
            guard let name = Self.norwegianMuscleNames[
                normalized
                    .replacingOccurrences(of: "_", with: " ")
                    .replacingOccurrences(of: "-", with: " ")
            ] else {
                return value
            }
            norwegian = name
        }

        return ATHLTHLocalization.choose(
            english: value,
            norwegian: norwegian
        )
    }

    /// Anatomical muscle names used by the offline exercise catalog.
    private static let norwegianMuscleNames: [String: String] = [
        "abductors": "Utsiden av hoften",
        "anterior deltoid": "Fremside skulder",
        "biceps brachii": "Biceps",
        "brachialis": "Biceps",
        "brachioradialis": "Underarmer",
        "forearm extensors": "Underarmer",
        "forearm flexors": "Underarmer",
        "gastrocnemius": "Legger",
        "gluteus maximus": "Sete",
        "gluteus medius": "Side av setet",
        "infraspinatus teres minor": "Skulderrotatorer",
        "lateral deltoid": "Side skulder",
        "latissimus dorsi": "Brede ryggmuskler",
        "obliques": "Skrå magemuskler",
        "pectoralis major": "Bryst",
        "posterior deltoid": "Bakside skulder",
        "quadratus lumborum": "Nedre rygg",
        "rectus abdominis": "Rette magemuskler",
        "rhomboids": "Øvre rygg",
        "serratus anterior": "Sagtannmuskel",
        "soleus": "Legger",
        "supraspinatus": "Skulderrotatorer",
        "tibialis anterior": "Leggframside",
        "transverse abdominis": "Dype magemuskler",
        "trapezius": "Nakke og øvre rygg",
        "triceps brachii": "Triceps"
    ]

    // Preserve the 20 retired catalog identifiers to exclude only these
    // entries from NEW exercise selection. Keep the underlying records and
    // translations intact for previously saved workouts on older versions.
    static let originalCoreSlugs: [String] = [
        "athlth-core-plank-shoulder-tap",
        "athlth-core-plank-jack",
        "athlth-core-plank-walkout",
        "athlth-core-rkc-plank",
        "athlth-core-hollow-body-rock",
        "athlth-core-toe-touch-crunch",
        "athlth-core-standing-cable-woodchop",
        "athlth-core-half-kneeling-cable-chop",
        "athlth-core-pallof-step-out",
        "athlth-core-banded-dead-bug-pulldown",
        "athlth-core-bird-dog-row",
        "athlth-core-side-plank-hip-dip",
        "athlth-core-side-plank-reach-through",
        "athlth-core-bear-plank-shoulder-tap",
        "athlth-core-windshield-wiper",
        "athlth-core-stir-the-pot",
        "athlth-core-swiss-ball-body-saw",
        "athlth-core-copenhagen-plank",
        "athlth-core-suitcase-march",
        "athlth-core-standing-knee-elbow-crunch"
    ]

    private static let retiredCoreSlugSet = Set(originalCoreSlugs)

    static func isRetiredOriginalCoreSlug(_ slug: String?) -> Bool {
        guard let slug else { return false }
        return retiredCoreSlugSet.contains(slug)
    }

    // Local aliases make Norwegian searches work without altering or
    // redistributing the upstream RepDB dataset.
    nonisolated static let norwegianExerciseNames: [String: String] = [
        "plank": "Planke",
        "side-plank": "Sideplanke",
        "crunches": "Magecrunch",
        "sit-ups": "Situps",
        "bicycle-crunch": "Sykkelcrunch",
        "reverse-crunches": "Omvendt crunch",
        "dead-bug": "Død bille",
        "bird-dog": "Fuglehund",
        "bodyweight-squat": "Knebøy med kroppsvekt",
        "bodyweight-reverse-lunge": "Bakoverutfall med kroppsvekt",
        "kettlebell-reverse-lunge": "Bakoverutfall med kettlebell",
        "incline-db-curl": "Bicepscurl med manualer på skråbenk",
        "hollow-body-hold": "Hollow hold",
        "russian-twist": "Russisk rotasjon",
        "hanging-knee-raise": "Hengende kneløft",
        "hanging-leg-raise": "Hengende beinhev",
        "lying-leg-raise": "Liggende beinhev",
        "cable-crunch": "Magecrunch i kabel",
        "cable-pallof-press": "Pallof press",
        "ab-wheel-rollout": "Magehjul",
        "flutter-kicks": "Saksespark",
        "mountain-climbers": "Fjellklatrer",
        "dragon-flag": "Dragon flag",
        "heel-touches": "Hælberøring",
        "machine-back-extension": "Rygghev i maskin",
        "back-extension": "Rygghev",
        "athlth-core-plank-shoulder-tap": "Planke med skulderklapp",
        "athlth-core-plank-jack": "Plankehopp",
        "athlth-core-plank-walkout": "Plankegange",
        "athlth-core-rkc-plank": "RKC-planke",
        "athlth-core-hollow-body-rock": "Hollow rock",
        "athlth-core-toe-touch-crunch": "Tåberøring med crunch",
        "athlth-core-standing-cable-woodchop": "Stående kabelrotasjon",
        "athlth-core-half-kneeling-cable-chop": "Knående kabelrotasjon",
        "athlth-core-pallof-step-out": "Pallof steg ut",
        "athlth-core-banded-dead-bug-pulldown": "Dead bug med strikk",
        "athlth-core-bird-dog-row": "Bird dog med roing",
        "athlth-core-side-plank-hip-dip": "Sideplanke med hoftesenk",
        "athlth-core-side-plank-reach-through": "Sideplanke med rotasjon",
        "athlth-core-bear-plank-shoulder-tap": "Bjørneplanke med skulderklapp",
        "athlth-core-windshield-wiper": "Vindusvisker",
        "athlth-core-stir-the-pot": "Rør i gryten",
        "athlth-core-swiss-ball-body-saw": "Plankesag på ball",
        "athlth-core-copenhagen-plank": "Copenhagen-planke",
        "athlth-core-suitcase-march": "Koffertmarsj",
        "athlth-core-standing-knee-elbow-crunch": "Stående kne-til-albue"
    ]

    // Written specifically for ATHLTH: not copied from the RepDB
    // descriptions or translations. The RepDB photo and exercise
    // attribution remain attached to the original library entry.
    static let norwegianCoreInstructions: [String: [String]] = [
        "plank": ["Plasser albuene under skuldrene og strekk kroppen ut.",
                  "Hold magen aktiv og pust rolig uten å svaie i korsryggen."],
        "side-plank": ["Støtt deg på underarmen med skulderen rett over albuen.",
                       "Løft hoften og hold kroppen i en rett linje."],
        "crunches": ["Ligg på ryggen med knærne bøyd og føttene i gulvet.",
                     "Løft øvre del av ryggen kontrollert og senk rolig tilbake."],
        "sit-ups": ["Ligg på ryggen med bøyde knær.",
                    "Rull overkroppen kontrollert opp og senk den rolig ned igjen."],
        "bicycle-crunch": ["Ligg på ryggen med hendene lett ved hodet.",
                          "Roter skulderen mot motsatt kne og bytt side i rolig tempo."],
        "reverse-crunches": ["Ligg på ryggen og trekk knærne mot brystet.",
                             "Rull bekkenet forsiktig opp og senk det kontrollert."],
        "dead-bug": ["Ligg på ryggen med armer og ben løftet.",
                     "Senk motsatt arm og ben rolig uten å miste kontakten i korsryggen."],
        "bird-dog": ["Stå på alle fire med hendene under skuldrene.",
                     "Strekk motsatt arm og ben ut, hold bekkenet stabilt og bytt."],
        "hollow-body-hold": ["Ligg på ryggen og press korsryggen lett mot gulvet.",
                             "Løft skuldre og ben så langt du kan med god kontroll."],
        "russian-twist": ["Sitt med bøyde knær og en lett bakoverlent overkropp.",
                          "Roter rolig fra side til side uten å rykke."],
        "hanging-knee-raise": ["Heng stabilt i en stang med kontrollert grep.",
                               "Trekk knærne opp, unngå sving og senk langsomt."],
        "hanging-leg-raise": ["Heng i en stang og stabiliser overkroppen.",
                              "Løft bena kontrollert og senk uten å svinge."],
        "lying-leg-raise": ["Ligg flatt på ryggen med hendene langs sidene.",
                            "Løft bena kontrollert og senk til du fortsatt kan holde korsryggen stabil."],
        "cable-crunch": ["Still deg ved kabelapparatet og hold tauet ved hodet.",
                         "Bøy overkroppen ved å trekke ribbeina mot bekkenet, uten å dra med armene."],
        "cable-pallof-press": ["Stå sidelengs mot en kabel med håndtaket ved brystet.",
                               "Press hendene ut foran kroppen og motstå rotasjon."],
        "ab-wheel-rollout": ["Start på knærne med magehjulet under skuldrene.",
                              "Rull rolig frem så langt du klarer uten å svaie, og trekk tilbake."],
        "flutter-kicks": ["Ligg på ryggen med bena strukket.",
                          "Hold magen aktiv og bytt på å heve bena i små kontrollerte bevegelser."],
        "mountain-climbers": ["Start i en stabil høy plankeposisjon.",
                              "Før knærne vekselvis frem uten at hoftene løftes høyt."],
        "dragon-flag": ["Hold fast i et stabilt feste over hodet mens du ligger på ryggen.",
                        "Senk den strake kroppen svært kontrollert; velg en enklere variant ved behov."],
        "heel-touches": ["Ligg på ryggen med knærne bøyd og skuldrene litt hevet.",
                         "Nå vekselvis mot hælene med en liten sidebøy i overkroppen."],
        "athlth-core-plank-shoulder-tap": ["Start i høy planke med hendene under skuldrene.", "Berør motsatt skulder uten å svinge hoftene og bytt rolig side."],
        "athlth-core-plank-jack": ["Start i høy planke med føttene sammen.", "Hopp føttene kontrollert ut og inn mens overkroppen er stabil."],
        "athlth-core-plank-walkout": ["Stå oppreist og bøy deg frem mot gulvet.", "Gå med hendene ut i planke og tilbake før du reiser deg."],
        "athlth-core-rkc-plank": ["Støtt deg på underarmene med stram mage og sete.", "Trekk albuene svakt mot tærne uten å bevege deg, og pust rolig."],
        "athlth-core-hollow-body-rock": ["Ligg på ryggen og hold korsryggen forsiktig ned mot underlaget.", "Løft skuldre og bein og vugg kontrollert uten å miste spennet."],
        "athlth-core-toe-touch-crunch": ["Ligg på ryggen med beina pekt opp mot taket.", "Løft skulderbladene og strekk hendene opp mot tærne før du senker rolig."],
        "athlth-core-standing-cable-woodchop": ["Stå sidelengs mot et kabelapparat med håndtaket høyt.", "Trekk diagonalt ned foran kroppen mens du holder stabil mage."],
        "athlth-core-half-kneeling-cable-chop": ["Sett ett kne i gulvet og hold overkroppen høy.", "Trekk kabelen skrått ned uten å lene deg, og bytt side."],
        "athlth-core-pallof-step-out": ["Stå sidelengs mot kabelen med håndtaket ved brystet.", "Press armene ut og ta et kontrollert sidesteg uten å rotere."],
        "athlth-core-banded-dead-bug-pulldown": ["Ligg på ryggen med knærne over hoftene og strikk festet bak hodet.", "Hold strikken i spenn mens du strekker ett bein kontrollert ut."],
        "athlth-core-bird-dog-row": ["Støtt en hånd og motsatt kne mot en stabil benk.", "Strekk det frie beinet bak og ro en lett manual uten å vri hoftene."],
        "athlth-core-side-plank-hip-dip": ["Start i sideplanke med albuen under skulderen.", "Senk hoften litt mot gulvet og løft rolig tilbake."],
        "athlth-core-side-plank-reach-through": ["Hold en sideplanke og strekk øverste arm mot taket.", "Før armen under overkroppen og roter rolig tilbake."],
        "athlth-core-bear-plank-shoulder-tap": ["Stå på alle fire og løft knærne noen centimeter fra gulvet.", "Berør motsatt skulder uten å flytte hoftene."],
        "athlth-core-windshield-wiper": ["Ligg på ryggen med armene ut til siden og beina løftet.", "Før beina et kort stykke side til side uten å miste kontrollen."],
        "athlth-core-stir-the-pot": ["Støtt underarmene på en treningsball i plankeposisjon.", "Tegn små sirkler med albuene mens du stabiliserer hoftene."],
        "athlth-core-swiss-ball-body-saw": ["Plasser underarmene på en stabil treningsball i planke.", "Flytt kroppen rolig litt frem og tilbake uten å svaie i ryggen."],
        "athlth-core-copenhagen-plank": ["Støtt øverste bein på en stabil, polstret benk i sideplanke.", "Løft hoften og hold kroppen rett mens innside lår jobber."],
        "athlth-core-suitcase-march": ["Hold én manual eller kettlebell langs den ene siden.", "Marsjer rolig på stedet uten å lene deg bort fra vekten."],
        "athlth-core-standing-knee-elbow-crunch": ["Stå oppreist med hendene lett ved hodet.", "Løft kneet mot albuen på samme side uten å dra i nakken."]
    ]

    func localizedExerciseInstructions(_ entry: ExerciseLibraryEntry) -> [String] {
        guard ATHLTHLocalization.isNorwegian else {
            if entry.source != .custom,
               let reviewed = NorwegianExerciseText.englishRecord(for: entry.sourceIdentifier)?.instructions,
               !reviewed.isEmpty {
                return reviewed
            }
            return entry.exercise.instructions
        }
        if let reviewed = NorwegianExerciseText.record(
            for: entry.sourceIdentifier
        )?.instructions, !reviewed.isEmpty {
            return reviewed
        }
        if let key = entry.sourceIdentifier {
            if let native = Self.nativeNorwegianInstructions[key] {
                return native
            }
            if (entry.source == .repDB ||
                (entry.source == .athlthCatalog &&
                 key.hasPrefix("athlth-core-"))),
               let steps = Self.norwegianCoreInstructions[key] {
                return steps
            }
        }
        guard entry.source == .repDB else { return entry.exercise.instructions }
        return entry.exercise.instructions.map {
            NorwegianExerciseAutoTranslation.shared.translated($0) ?? $0
        }
    }

    func localizedExerciseName(_ entry: ExerciseLibraryEntry) -> String {
        guard ATHLTHLocalization.isNorwegian, entry.source != .custom else {
            return entry.name
        }
        if entry.sourceIdentifier == "incline-treadmill-walk" { return "Gå på tredemølle med stigning" }
        if ["athlth-native-treadmill-walking", "treadmill-walking"].contains(entry.sourceIdentifier ?? "") { return "Gå på tredemølle" }
        if let reviewed = NorwegianExerciseText.name(for: entry.sourceIdentifier),
           !reviewed.isEmpty {
            return reviewed
        }
        if let id = entry.sourceIdentifier {
            if let native = Self.nativeNorwegianNames[id] { return native }
            if let alias = Self.norwegianExerciseNames[id] { return alias }
        }
        let curated = ATHLTHExerciseNameLocalization.norwegianName(for: entry.name)
        if curated != entry.name { return curated }
        return NorwegianExerciseAutoTranslation.shared.translated(entry.name)
            ?? entry.name
    }

    func libraryRowName(_ entry: ExerciseLibraryEntry) -> String {
        synchronizeSearchLanguage()
        let revision = NorwegianExerciseAutoTranslation.shared.revision
        if displayNameRevision != revision {
            if lastSearchTranslationRevision != revision {
                cachedAlphabetSortKeys = [:]
            }
            displayNameRevision = revision
        }
        if let name = cachedAlphabetSortKeys[entry.id] { return name }
        let name = localizedExerciseName(entry)
        cachedAlphabetSortKeys[entry.id] = name
        return name
    }

    func localizedExerciseSummary(_ entry: ExerciseLibraryEntry) -> String? {
        guard ATHLTHLocalization.isNorwegian else {
            if entry.source != .custom,
               let reviewed = NorwegianExerciseText.englishRecord(for: entry.sourceIdentifier)?.summary,
               !reviewed.isEmpty {
                return reviewed
            }
            return entry.summary
        }
        if let id = entry.sourceIdentifier, let summary = Self.coreCollectionNorwegianSummaries[id] { return summary }
        if let reviewed = NorwegianExerciseText.record(
            for: entry.sourceIdentifier
        )?.summary, !reviewed.isEmpty {
            return reviewed
        }
        if entry.sourceIdentifier == "athlth-native-weighted-plank" {
            return "En planke med ekstra belastning fra en vektskive som utfordrer kjernestyrke og stabilitet."
        }
        if let id = entry.sourceIdentifier,
           let native = Self.nativeNorwegianInstructions[id] {
            return native.first
        }
        guard let original = entry.summary else { return nil }
        if entry.source == .repDB {
            return NorwegianExerciseAutoTranslation.shared.translated(original)
                ?? original
        }
        return original
    }

    func localizedExerciseTips(_ entry: ExerciseLibraryEntry) -> [String] {
        if ATHLTHLocalization.isNorwegian, let id = entry.sourceIdentifier, id.hasPrefix("athlth-native-"), let tip = Self.coreCollectionTips[String(id.dropFirst("athlth-native-".count))] { return [tip.norwegian] }
        guard entry.source != .custom else { return entry.tips }
        guard ATHLTHLocalization.isNorwegian else {
            if let reviewed = NorwegianExerciseText.englishRecord(for: entry.sourceIdentifier)?.tips,
               !reviewed.isEmpty {
                return reviewed
            }
            return entry.tips
        }
        if let reviewed = NorwegianExerciseText.record(
            for: entry.sourceIdentifier
        )?.tips, !reviewed.isEmpty {
            return reviewed
        }
        guard entry.source == .repDB else { return entry.tips }
        return entry.tips.map {
            NorwegianExerciseAutoTranslation.shared.translated($0) ?? $0
        }
    }

    func localizedEquipmentTitle(_ value: String) -> String {
        NorwegianExerciseText.equipment(value)
    }

    func localizedDifficultyTitle(_ value: String) -> String {
        NorwegianExerciseText.difficulty(value)
    }

    func localizedCategoryTitle(_ value: String) -> String {
        NorwegianExerciseText.category(value)
    }

    private static let norwegianMuscleSearchTerms: [String: [String]] = [
        "core": ["mage", "magen", "magemuskler", "kjerne", "kjernemuskler", "buk", "skråmage"],
        "back": ["rygg", "ryggmuskler", "rygghev"],
        "lower back": ["korsrygg", "nedrerygg", "ryggstrekkere"],
        "chest": ["bryst"],
        "shoulders": ["skulder", "skuldre"],
        "glutes": ["sete", "rumpa", "setemuskler"],
        "quadriceps": ["forsidelår", "lår", "bein"],
        "hamstrings": ["bakside", "bakside lår"],
        "calves": ["legger", "tåhev"],
        "hip flexors": ["hoftebøyer", "hoftebøyere"]
    ]

    // Reuse all reviewed historical names for RepDB search, including the
    // Norwegian names on old ATHLTH plan steps. Build once, not per keystroke.
    private static let reviewedDuplicateSearchTerms: [String: [String]] = {
        var result: [String: [String]] = [:]
        for seed in nativeSeeds {
            let slug = "athlth-native-" + seed.slug
            if let target = ATHLTHExerciseReferenceResolver.reviewedNativeDuplicates[slug] {
                result[target, default: []].append(contentsOf: [seed.name, seed.norwegianName])
            }
        }
        return result
    }()

    static func searchableNorwegianTerms(
        sourceIdentifier: String?,
        englishName: String = "",
        bodyPart: String?,
        primaryMuscles: [String]
    ) -> String {
        var words: [String] = []
        // Alias on existing licensed RepDB entries rather than creating a
        // duplicate ATHLTH-native exercise with a different historical ID.
        let nameAndID = (englishName + " " + (sourceIdentifier ?? ""))
            .replacingOccurrences(of: "-", with: " ")
            .lowercased()
        if nameAndID.contains("incline") &&
            (nameAndID.contains("dumbbell") || nameAndID.contains("db ")) &&
            (nameAndID.contains("press") || nameAndID.contains("bench")) {
            words.append("Skråbenk med manualer")
        }
        // Search synonyms for confirmed barbell deadlift identities. Exact
        // movement variants remain separate: Romanian is never "Markløft".
        let sourceName = ATHLTHExerciseReferenceResolver.key(englishName)
        if sourceName == "rowing machine" {
            words.append("Romaskin Roing RowErg Rowing Erg")
        }
        if ["deadlift", "conventional deadlift", "barbell deadlift"]
            .contains(sourceName) {
            words.append("Markløft")
        } else if sourceName == "romanian deadlift" {
            words.append("Rumensk markløft")
        }
        if let sourceIdentifier {
            words.append(contentsOf: reviewedDuplicateSearchTerms[sourceIdentifier] ?? [])
            if sourceIdentifier == "v-ups" {
                words.append("V-ups V-up V ups V up V-ups uten vekt V-situps V situps")
            }
            if sourceIdentifier == "athlth-native-iron-grip" {
                words.append("Iron Grip iron grip farmer hold grep")
            }
            if sourceIdentifier == "athlth-native-wall-sit" || sourceIdentifier == "wall-sit" {
                words.append("Veggsitt wall sit vegg sitt")
            }
            if let localized = norwegianExerciseNames[sourceIdentifier] {
                words.append(localized)
            }
            if let localized = nativeNorwegianNames[sourceIdentifier] {
                words.append(localized)
            }
        }
        let groups = ([bodyPart].compactMap { $0 } + primaryMuscles)
            .map {
                $0.replacingOccurrences(of: "_", with: " ").lowercased()
            }
        for (muscle, synonyms) in norwegianMuscleSearchTerms {
            if groups.contains(where: { $0 == muscle || $0.contains(muscle) }) {
                words.append(contentsOf: synonyms)
            }
        }
        return words.joined(separator: " ")
    }

    var allExercises: [ExerciseLibraryEntry] {
        if let cachedAllExercises {
            return cachedAllExercises
        }

        let resolved =
            (
                customExercises +
                athlthCatalogExercises +
                repDBExercises
            )
            // Retired catalog records remain in the identity index to keep
            // historic workouts with explicit UUIDs resolvable. They are
            // removed only from new selections below.
            .reduce(
                into:
                    [UUID:
                        ExerciseLibraryEntry]()
            ) {
                result,
                entry in
                result[entry.id] =
                    entry
            }
            .values
            .sorted {
                $0.canonicalName
                    .localizedCaseInsensitiveCompare(
                        $1.canonicalName
                    ) ==
                    .orderedAscending
            }

        cachedAllExercises = resolved
        return resolved
    }

    // Inbox rows must never build the full exercise index on first display.
    func cachedInvitationArtwork(for id: UUID) -> ExerciseLibraryEntry? {
        guard let index = cachedEntriesByID else { return nil }
        let canonical = ATHLTHExerciseReferenceResolver.canonicalReviewedID(id)
        return index[canonical] ?? index[id]
    }

    // Build the identity index once per catalog revision, not per live tick.
    func entry(withID id: UUID) -> ExerciseLibraryEntry? {
        if cachedEntriesByID == nil {
            cachedEntriesByID = Dictionary(uniqueKeysWithValues: allExercises.map { ($0.id, $0) })
        }
        let canonical = ATHLTHExerciseReferenceResolver.canonicalReviewedID(id)
        return cachedEntriesByID?[canonical] ?? cachedEntriesByID?[id]
    }

    func entryForWorkoutArtwork(_ block: WorkoutTemplateBlock) -> ExerciseLibraryEntry? {
        guard block.kind == .exercise || block.exerciseID != nil || block.exerciseSlug != nil else { return nil }
        let key = WorkoutArtworkKey(kind: block.kind, norwegian: ATHLTHLocalization.isNorwegian,
                                    locale: Locale.current.identifier,
                                    id: block.exerciseID, slug: block.exerciseSlug,
                                    title: block.title, snapshot: block.exerciseSnapshot)
        return workoutArtworkMemo.value(for: key) {
            ATHLTHExerciseReferenceResolver.resolve(block, in: allExercises)
        }
    }

    func entryForLiveArtwork(_ snapshot: ExerciseSnapshot) -> ExerciseLibraryEntry? {
        if let id = snapshot.libraryExerciseID { return entry(withID: id) }
        let locale = Locale.current
        func normalized(_ name: String) -> String {
            Self.liveCanonicalNameKey(name.trimmingCharacters(in: .whitespacesAndNewlines), locale: locale)
        }
        let key = LiveArtworkKey(name: normalized(snapshot.name),
                                 imageURL: snapshot.imageURL, locale: locale.identifier)
        return liveArtworkMemo.value(for: key) {
            let entries = allExercises
            if let url = snapshot.imageURL,
               let exact = entries.first(where: {
                   $0.exercise.imageURL == url || $0.imageStartURL == url || $0.imagePeakURL == url
               }) { return exact }
            let matches = entries.filter { normalized($0.exercise.name) == key.name }
            return matches.first { $0.imagePeakURL != nil }
                ?? matches.first { !$0.exercise.instructions.isEmpty }
                ?? matches.first
        }
    }

    static func liveCanonicalNameKey(_ name: String, locale: Locale = .current) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
            .lowercased()
    }

    func entry(matchingLiveCanonicalName name: String) -> ExerciseLibraryEntry? {
        let locale = Locale.current
        if cachedEntriesByCanonicalName == nil || canonicalLookupLocale != locale.identifier {
            var index: [String: ExerciseLibraryEntry] = [:]
            let entries = allExercises
            let canonicalByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            for entry in entries {
                let key = Self.liveCanonicalNameKey(entry.canonicalName, locale: locale)
                let canonical = canonicalByID[ATHLTHExerciseReferenceResolver.canonicalReviewedID(entry.id)] ?? entry
                if index[key] == nil { index[key] = canonical }
            }
            cachedEntriesByCanonicalName = index
            canonicalLookupLocale = locale.identifier
        }
        return cachedEntriesByCanonicalName?[Self.liveCanonicalNameKey(name, locale: locale)]
    }

    /// The athlete sees only familiar major groups. Detailed RepDB names
    /// remain unchanged in exercise records, muscle maps, saved plans, etc.
    static let commonMuscleFilters = WatchStrengthExerciseFilter.muscleFilters.compactMap(\.canonicalMuscle)

    /// Collapse technical muscle and body-part names into the simple library
    /// filters. This is presentation/search mapping, not a metadata rewrite.
    nonisolated static func canonicalMuscleFilter(_ raw: String) -> String {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .lowercased()

        if key == "all" { return "All" }
        if ["chest", "pecs", "pectoral"].contains(key) ||
            key.contains("pectoralis") || key.contains("serratus anterior") {
            return "Chest"
        }
        if ["back", "lower back", "upper back", "lats",
            "traps", "rhomboids", "erector spinae",
            "spinal erectors"].contains(key) ||
            key.contains("latissimus") || key.contains("rhomboid") ||
            key.contains("quadratus lumborum") ||
            key.contains("trapezius") || key.contains("spinae") {
            return "Back"
        }
        if ["shoulders", "shoulder", "rotator cuff"].contains(key) ||
            key.contains("deltoid") || key.contains("supraspinatus") ||
            key.contains("infraspinatus") || key.contains("teres minor") {
            return "Shoulders"
        }
        if key.contains("tricep") || key.contains("anconeus") {
            return "Triceps"
        }
        if ["biceps", "brachialis", "brachioradialis",
            "forearms", "forearm", "lower arms", "lower arm"].contains(key) ||
            key.contains("bicep") || key.contains("brachialis") ||
            key.contains("brachioradialis") || key.contains("forearm flexor") || key.contains("forearm extensor") {
            return "Biceps"
        }
        if ["core", "waist", "abs", "abdominals",
            "abdominal", "obliques", "oblique"].contains(key) ||
            key.contains("abdomin") || key.contains("oblique") {
            return "Core"
        }
        if ["glutes", "glute", "buttocks", "hips",
            "hip abductors", "abductors", "outer thigh",
            "piriformis"].contains(key) ||
            key.contains("gluteus") || key.contains("abductor") {
            return "Glutes"
        }
        if ["calves", "calf", "lower legs", "lower leg",
            "gastrocnemius", "soleus", "tibialis anterior"].contains(key) ||
            key.contains("gastrocnemius") || key.contains("soleus") ||
            key.contains("tibialis") {
            return "Calves"
        }
        if ["legs", "leg", "upper legs", "upper leg",
            "thighs", "thigh", "quads", "quadriceps", "hamstrings",
            "adductors", "adductor", "inner thigh", "hip flexors",
            "hip flexor", "rectus femoris", "sartorius",
            "iliopsoas", "gracilis"].contains(key) ||
            key.contains("quadricep") || key.contains("hamstring") ||
            key.contains("adductor") || key.contains("vastus") {
            return "Legs"
        }
        return raw
    }

    /// Muscle names in the language of the app, without repetitions.
    nonisolated static func muscleNames(_ raw: [String], limit: Int) -> String {
        var names: [String] = []
        for value in raw {
            let simple = canonicalMuscleFilter(value)
            let name: String
            if let group = ExerciseMuscleGroup(rawValue: value.capitalized) ?? ExerciseMuscleGroup(rawValue: simple) {
                name = group.title
            } else if simple == "Legs" {
                name = ATHLTHLocalization.choose(english: "Legs", norwegian: "Bein")
            } else {
                name = value
            }
            if !names.contains(name) { names.append(name) }
        }
        return names.prefix(limit).joined(separator: " · ")
    }

    var bodyParts: [String] {
        Self.commonMuscleFilters
    }

    /// Library-only equipment projection. RepDB omits equipment for many
    /// bodyweight movements, including some that require a bench or support.
    /// Do not change saved exercises, execution requirements or source IDs.
    private static let missingEquipmentOverrides: [String: [String]] = [
        "back-extension": ["Back Extension Bench"],
        "bench-decline-plank-hold": ["Flat Bench"],
        "bench-dips": ["Flat Bench"],
        "bench-leg-pull-in": ["Flat Bench"],
        "box-squat": ["Box"],
        "captains-chair-knee-raise": ["Dip Station"],
        "captains-chair-leg-raise": ["Dip Station"],
        "decline-crunch": ["Decline Bench"],
        "decline-push-up": ["Flat Bench"],
        "deficit-push-ups": ["Other"],
        "doorway-chest-stretch": ["Other"],
        "dragon-flag": ["Other"],
        "hyperextension-hold-bench": ["Back Extension Bench"],
        "incline-push-ups": ["Flat Bench"],
        "step-up-to-balance": ["Step Platform"],
        "step-ups": ["Step Platform"],
        "triceps-dip-hold-bench": ["Flat Bench"],
        "legs-up-the-wall": ["Wall"],
        "wall-hamstring-stretch": ["Wall"],
        "wall-push-ups": ["Wall"],
        "wall-sit": ["Wall"],
        "supported-single-leg-stand": ["Other"],
        "supported-shoulderstand": ["Other"]
    ]

    static func browseEquipment(_ entry: ExerciseLibraryEntry) -> [String] {
        if !entry.exercise.equipment.isEmpty { return entry.exercise.equipment }
        guard entry.source == .repDB, let slug = entry.sourceIdentifier else { return [] }
        return missingEquipmentOverrides[slug] ?? ["Bodyweight"]
    }

    static func usesOnlyBodyweight(_ equipment: [String]) -> Bool {
        !equipment.isEmpty && equipment.allSatisfy { browseEquipmentKey($0) == "bodyweight" }
    }

    static func browseEquipmentKey(_ value: String) -> String {
        let key = value.lowercased().replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch key {
        case "dumbbell", "dumbbells", "dumbbell pair": return "dumbbell"
        case "kettlebell", "kettlebells": return "kettlebell"
        case "barbell", "barbells": return "barbell"
        case "battle rope", "battle ropes": return "battle rope"
        case "pull up bar", "pullup bar": return "pull up bar"
        case "resistance band", "resistance bands": return "resistance band"
        case "loop band", "mini band": return "loop band"
        case "bodyweight", "body weight", "no equipment", "none": return "bodyweight"
        case "plate", "plates", "weight plate": return "plates"
        case "rowing machine", "rower", "rowerg": return "rower"
        case "ski erg", "skierg": return "ski erg"
        case "bosu ball", "balance dome": return "bosu ball"
        case "stability ball", "exercise ball": return "stability ball"
        default: return key
        }
    }

    var browseEquipmentOptions: [String] {
        if let cachedBrowseEquipmentOptions { return cachedBrowseEquipmentOptions }
        let values = selectableExercises.flatMap(Self.browseEquipment)
        let options = Array(Set(values.map(Self.browseEquipmentKey))).sorted()
        cachedBrowseEquipmentOptions = options
        return options
    }

    var equipmentOptions: [String] {
        if let cachedEquipmentOptions {
            return cachedEquipmentOptions
        }

        let resolved =
            Array(
                Set(
                    selectableExercises.flatMap {
                        $0.exercise.equipment
                    }
                )
            )
            .sorted()

        cachedEquipmentOptions = resolved
        return resolved
    }

    private func invalidateDerivedCaches() {
        catalogRevision &+= 1
        cachedAllExercises = nil
        cachedEntriesByID = nil
        cachedEntriesByCanonicalName = nil
        canonicalLookupLocale = nil
        liveArtworkMemo.clear()
        workoutArtworkMemo.clear()
        displayNameRevision = -1
        cachedSelectableExercises = nil
        cachedPrimaryFilters.removeAll()
        cachedEquipmentKeys.removeAll()
        cachedBodyParts = nil
        cachedEquipmentOptions = nil
        cachedBrowseEquipmentOptions = nil
        cachedSearchText = [:]
        cachedTranslatedSearchNames = [:]
        cachedAlphabetSortKeys = [:]
        lastSearchRequest = nil
        lastSearchTranslationRevision = -1
        lastSearchLanguageIsNorwegian = nil
        lastSearchResults = []
        orderedSelectable = nil
        alphabetTranslationRevision = -1
        searchMemo.clear()
    }

    /// Fetch only when needed. An existing on-device RepDB snapshot is never
    /// replaced by an error, a failed download or an implausibly small catalog.
    /// Manual refresh works even when the last successful sync is recent.
    func refresh(force: Bool = false) async {
        if !force, !repDBExercises.isEmpty, let lastUpdated,
           Date().timeIntervalSince(lastUpdated) < 7 * 24 * 3_600 {
            return
        }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            var request = URLRequest(url: datasetURL)
            request.timeoutInterval = 30
            request.cachePolicy = force
                ? .reloadIgnoringLocalCacheData
                : .returnCacheDataElseLoad
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                throw ExerciseLibraryError.httpStatus(http.statusCode)
            }

            // RepDB can contain thousands of exercises. Decoding its full
            // JSON on the MainActor previously blocked tab animations.
            let dataset = try await Task.detached(priority: .utility) {
                try JSONDecoder().decode(RepDBDataset.self, from: data)
            }.value
            try Task.checkCancellation()
            var mapped: [ExerciseLibraryEntry] = []
            mapped.reserveCapacity(dataset.exercises.count)
            // Mapping uses local bundle URLs and canonical exercise IDs.
            // Keep it on the store's actor, but yield between small batches
            // so tab-bar gestures and scrolling retain frame opportunities.
            for start in stride(
                from: 0, to: dataset.exercises.count, by: 48
            ) {
                try Task.checkCancellation()
                let end = min(start + 48, dataset.exercises.count)
                mapped.append(contentsOf:
                    dataset.exercises[start..<end].map(mapRepDB)
                )
                await Task.yield()
            }
            guard mapped.count >= max(400, repDBExercises.count),
                  Set(mapped.map(\.id)).count == mapped.count else {
                throw ExerciseLibraryError.invalidDataset
            }

            // Only switch the visible library after a complete validated decode.
            if repDBExercises != mapped {
                repDBExercises = mapped
                invalidateDerivedCaches()
            }
            let expected = dataset.count ?? mapped.count
            if repDBExpectedCount != expected { repDBExpectedCount = expected }
            lastUpdated = Date()
            publishPublicSnapshot()
            await persistRepDBCache(data)
        } catch is CancellationError {
            // Switching away from Train cancels optional downloads; that is
            // not a user-visible library error or a reason to reload disk.
            return
        } catch {
            errorMessage = error.localizedDescription
            if repDBExercises.isEmpty {
                loadCachedRepDB()
                publishPublicSnapshot()
            }
        }
    }

    /// These curated additions have distinct user-requested variants that
    /// are not reliably available through the licensed upstream catalog.
    /// Unlike legacy original-core entries, they must appear in normal
    /// search, AI candidate lists, and all library selection surfaces.
    // Exercise use cases are editorial training-purpose labels, not efficacy scores.
    // Method-level evidence: PMID 31136014 (plyometrics), PMID 38165636
    // (running economy), PMID 30808663 (Nordic-inclusive prevention programmes).
    private static let expandedExerciseMetadata: [String: (category: String, difficulty: String, uses: [String])] = [
        "pogo-jumps": (category: "plyometric", difficulty: "Intermediate", uses: ["power","running"]),
        "drop-jump": (category: "plyometric", difficulty: "Advanced", uses: ["power"]),
        "standing-broad-jump": (category: "plyometric", difficulty: "Intermediate", uses: ["power"]),
        "skater-jumps": (category: "plyometric", difficulty: "Intermediate", uses: ["power","balance"]),
        "single-leg-hops": (category: "plyometric", difficulty: "Advanced", uses: ["power","balance","running"]),
        "hurdle-hops": (category: "plyometric", difficulty: "Advanced", uses: ["power"]),
        "bounding": (category: "plyometric", difficulty: "Advanced", uses: ["power","running"]),
        "medicine-ball-chest-pass": (category: "plyometric", difficulty: "Intermediate", uses: ["power"]),
        "belt-squat": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "pendulum-squat": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "safety-bar-squat": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "bayesian-curl": (category: "strength", difficulty: "Intermediate", uses: ["hypertrophy"]),
        "glute-ham-raise": (category: "strength", difficulty: "Advanced", uses: ["strength","hypertrophy"]),
        "reverse-hyperextension": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "seal-row": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "meadows-row": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "b-stance-barbell-deadlift": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy"]),
        "backward-sled-drag": (category: "functional", difficulty: "Intermediate", uses: ["strength","endurance"]),
        "bent-knee-calf-raise": (category: "strength", difficulty: "Beginner", uses: ["strength","running"]),
        "wall-tibialis-raise": (category: "strength", difficulty: "Beginner", uses: ["strength","running"]),
        "step-down": (category: "strength", difficulty: "Beginner", uses: ["strength","balance","running"]),
        "a-skip": (category: "functional", difficulty: "Intermediate", uses: ["running","coordination"]),
        "b-skip": (category: "functional", difficulty: "Advanced", uses: ["running","coordination"]),
        "ankling": (category: "functional", difficulty: "Beginner", uses: ["running","coordination"]),
        "wall-knee-drive": (category: "functional", difficulty: "Beginner", uses: ["running","coordination"]),
        "straight-leg-bounds": (category: "plyometric", difficulty: "Advanced", uses: ["power","running"]),
        "spanish-squat": (category: "strength", difficulty: "Intermediate", uses: ["strength"]),
        "assisted-nordic-curl": (category: "strength", difficulty: "Intermediate", uses: ["strength","hypertrophy","eccentric"]),
        "short-foot-exercise": (category: "functional", difficulty: "Beginner", uses: ["balance","foot"]),
        "toe-yoga": (category: "functional", difficulty: "Beginner", uses: ["balance","foot"]),
        "push-up-plus": (category: "strength", difficulty: "Beginner", uses: ["strength","stability"]),
        "wall-slide": (category: "mobility", difficulty: "Beginner", uses: ["mobility","stability"]),
        "side-lying-external-rotation": (category: "strength", difficulty: "Beginner", uses: ["strength","stability"]),
        "star-excursion-balance": (category: "functional", difficulty: "Intermediate", uses: ["balance","stability"]),
        "single-leg-balance": (category: "functional", difficulty: "Beginner", uses: ["balance","stability"]),
        "sit-to-stand": (category: "strength", difficulty: "Beginner", uses: ["strength","balance"]),
        "lateral-step-up": (category: "strength", difficulty: "Beginner", uses: ["strength","balance"]),
        "eccentric-heel-drop": (category: "strength", difficulty: "Intermediate", uses: ["strength","eccentric"])
    ]

    private static let reviewedExerciseUses: [String: [String]] = [
        "nordic-hamstring-curl": ["strength","hypertrophy","eccentric"],
        "copenhagen-plank": ["strength","stability"],
        "copenhagen-plank-raises": ["strength","stability"],
        "bent-knee-copenhagen-raises": ["strength","stability"],
        "hex-bar-deadlift": ["strength","hypertrophy","power"],
        "seated-leg-curl": ["strength","hypertrophy"],
        "romanian-deadlift": ["strength","hypertrophy"],
        "bulgarian-split-squat": ["strength","hypertrophy"],
        "suitcase-carry": ["strength","stability"],
        "landmine-press": ["strength","hypertrophy"],
        "reverse-nordic-curl": ["strength","hypertrophy"],
        "box-jump": ["power"],
        "jump-squat": ["power"],
        "standing-calf-raise": ["strength","hypertrophy","running"],
        "seated-calf-raise": ["strength","hypertrophy"],
        "kettlebell-turkish-get-ups": ["strength","stability","coordination"],
        "weighted-dips": ["strength","hypertrophy"],
        "cable-overhead-tricep-extension": ["strength","hypertrophy"]
    ]

    static func exerciseUseCases(_ entry: ExerciseLibraryEntry) -> [String] {
        guard entry.source != .custom, let identifier = entry.sourceIdentifier else { return [] }
        let slug = identifier.hasPrefix("athlth-native-")
            ? String(identifier.dropFirst("athlth-native-".count)) : identifier
        let preferred = expandedExerciseMetadata[slug]?.uses ?? reviewedExerciseUses[slug] ?? []
        let allowed = Set(["strength", "hypertrophy", "power", "running", "balance", "coordination", "stability", "mobility", "endurance", "eccentric", "foot", "core"])
        var seen = Set<String>()
        let category = entry.category?.lowercased() ?? ""
        var defaults: [String] = []
        if ["strength", "core", "olympic", "powerlifting"].contains(category) {
            defaults.append("strength")
        }
        if ["olympic", "plyometric", "plyometrics"].contains(category) { defaults.append("power") }
        if ["stretching", "stretch", "mobility", "yoga"].contains(category) { defaults.append("mobility") }
        if category == "cardio" { defaults.append("endurance") }
        if ["battle-ropes", "battle-rope-double-slam", "burpees", "mountain-climbers",
            "rowing-machine", "ski-erg", "athlth:rowing", "athlth:skierg"].contains(identifier) {
            defaults += ["strength", "endurance"]
        }
        if ["heel-flicks", "high-knees", "running", "treadmill-running"].contains(identifier) {
            defaults.append("running")
        }
        return (preferred + entry.catalogTrainingUses + defaults).filter { allowed.contains($0) && seen.insert($0).inserted }
    }

    static func localizedExerciseUseCase(_ value: String) -> String {
        let labels: [String: (String, String)] = [
            "strength": ("Strength", "Styrke"),
            "hypertrophy": ("Muscle growth", "Muskelvekst"),
            "power": ("Explosiveness", "Eksplosivitet"),
            "running": ("Running-specific", "Løpsspesifikk"),
            "balance": ("Balance", "Balanse"),
            "coordination": ("Coordination", "Koordinasjon"),
            "stability": ("Stability", "Stabilitet"),
            "mobility": ("Mobility", "Mobilitet"),
            "endurance": ("Muscular endurance", "Muskelutholdenhet"),
            "eccentric": ("Eccentric strength", "Eksentrisk styrke"),
            "foot": ("Foot control", "Fotkontroll"),
            "core": ("Core strength", "Kjernestyrke")
        ]
        guard let label = labels[value] else { return value }
        return ATHLTHLocalization.choose(english: label.0, norwegian: label.1)
    }

    static let featuredNativeExerciseSlugs: Set<String> = Set([
        "athlth-native-treadmill-walking",
        "athlth-native-incline-treadmill-running",
        "athlth-native-hill-running",
        "athlth-native-hill-walking",
        "athlth-native-stair-running",
        "athlth-native-stair-walking",
        "athlth-native-v-ups",
        "athlth-native-weighted-v-ups",
        "athlth-native-90-degree-crunch",
        "athlth-native-hanging-oblique-knee-raise",
        "athlth-native-trx-pike",
        "athlth-native-trx-bosu-pike",
        "athlth-native-strict-toes-to-bar",
        "athlth-native-up-down-carry",
        "athlth-native-reverse-crunch-with-lift",
        "athlth-native-short-side-plank",
        "athlth-native-copenhagen-plank-leg-raise",
        "athlth-native-ab-mat-reverse-crunch",
        "athlth-native-garhammer-raise",
        "athlth-native-face-away-cable-crunch",
        "athlth-native-ab-mat-crunch",
        "athlth-native-plank-pull-through",
        "athlth-native-weighted-decline-crunch",
        "athlth-native-tabletop-sit-up",
        "athlth-native-free-strength-training",
        // Exact catalog references missing from the standard RepDB roster
        // must remain discoverable in Exercises even with RepDB installed.
        "athlth-native-cable-curl",
        "athlth-native-chin-up",
        "athlth-native-dumbbell-row",
        "athlth-native-leg-curl",
        "athlth-native-lateral-raise-unspecified",
        "athlth-native-power-clean",
        "athlth-native-skullcrusher",
        "athlth-native-weighted-plank",
        "athlth-native-iron-grip"
    ]).union(expandedExerciseMetadata.keys.map { "athlth-native-" + $0 })

    /// Older workout plans may still reference these stable ATHLTH-native
    /// identifiers. Keep their underlying records for history and replay,
    /// but remove redundant new choices and the retired internal test squat
    /// from the library. Licensed RepDB originals are not modified.
    static let retiredNativeDuplicateSlugs: Set<String> = [
        "athlth-native-weighted-russian-twist",
        "athlth-native-six-inch-hold",
        "athlth-native-incline-dumbbell-bench-press",
        "athlth-native-hollow-body-hold",
        "athlth-native-test-bodyweight-squat"
    ]

    static func isRetiredNativeDuplicate(_ entry: ExerciseLibraryEntry) -> Bool {
        entry.source == .athlthCatalog &&
        entry.sourceIdentifier.map {
            retiredNativeDuplicateSlugs.contains($0)
        } == true
    }

    /// Source identifiers already used by the bundled strength programs.
    /// Unlike English/Norwegian titles, these IDs survive language changes.
    /// Computed once; never build a workout lookup during scrolling.
    static let referencedNativeExerciseSlugs: Set<String> = {
        // Includes curated strength, GymCoach, HYROX and imported Zoned
        // workouts: the same offline recipe inventory seen by the athlete.
        let workouts = WorkoutTemplateCatalogEntry.bundledCatalog
        return Set(workouts.flatMap { workout in
            workout.blocks.compactMap { block in
                guard block.kind == .exercise,
                      let slug = block.exerciseSlug,
                      slug.hasPrefix("athlth-native-")
                else { return nil }
                return slug
            }
        })
    }()

    /// HYROX and other offline source-backed stations also need the same
    /// visible link as GymCoach exercises, even when RepDB is installed.
    static let referencedFallbackExerciseSlugs: Set<String> =
        Set(fallbackATHLTHExercises.compactMap(\.sourceIdentifier))

    /// A native movement used by an existing workout must be findable in
    /// Exercises. Prefer the real visible RepDB record only when it is an
    /// unambiguous exact equivalent; otherwise expose the original native
    /// record rather than creating a duplicate exercise.
    var selectableExercises: [ExerciseLibraryEntry] {
        if let cachedSelectableExercises { return cachedSelectableExercises }
        let resolved: [ExerciseLibraryEntry]
        if repDBExercises.isEmpty {
            resolved = allExercises.filter {
                !Self.isRetiredNativeDuplicate($0) &&
                ($0.source != .athlthCatalog ||
                 !Self.isRetiredOriginalCoreSlug($0.sourceIdentifier))
            }
        } else {
            // Use the same reviewed equivalence rule as workout resolution.
            // A hidden native exercise must never resolve to itself when a
            // unique, selectable RepDB equivalent exists.
            let completeLibrary = allExercises
            let signpost = ATHLTHPerformance.begin("ExerciseCatalogProjection")
            defer { ATHLTHPerformance.end("ExerciseCatalogProjection", id: signpost) }
            let repDBBySlug = Dictionary(grouping: repDBExercises, by: { $0.sourceIdentifier ?? "" })
            let repDBByName = Dictionary(grouping: repDBExercises, by: {
                ATHLTHExerciseReferenceResolver.key($0.canonicalName)
            })
            func equivalent(_ entry: ExerciseLibraryEntry) -> ExerciseLibraryEntry {
                let slug = entry.sourceIdentifier ?? ""
                var candidates = repDBByName[ATHLTHExerciseReferenceResolver.key(entry.canonicalName)] ?? []
                if let target = ATHLTHExerciseReferenceResolver.reviewedReplacementSlug(id: nil, slug: slug) {
                    candidates += repDBBySlug[target] ?? []
                }
                // The original resolver has three reviewed name exceptions.
                // Include those candidates, then let it decide equivalence.
                switch slug {
                case "athlth-native-incline-dumbbell-bench-press":
                    candidates += repDBByName["incline dumbbell press"] ?? []
                    candidates += repDBByName["incline dumbbell bench press"] ?? []
                    candidates += repDBBySlug["incline-dumbbell-bench-press"] ?? []
                case "athlth-native-hollow-body-hold":
                    candidates += repDBByName["hollow body hold"] ?? []
                    candidates += repDBBySlug["hollow-body-hold"] ?? []
                case "athlth-native-bench-press":
                    candidates += repDBByName["bench press"] ?? []
                    candidates += repDBBySlug["bench-press"] ?? []
                case "athlth:rowing":
                    candidates += repDBByName["rowing machine"] ?? []
                default: break
                }
                var seen = Set<UUID>()
                return ATHLTHExerciseReferenceResolver.visibleEquivalent(
                    of: entry, in: candidates.filter { seen.insert($0.id).inserted }
                )
            }
            resolved = completeLibrary.filter { entry in
                if entry.source == .athlthCatalog,
                   let replacement = ATHLTHExerciseReferenceResolver.reviewedReplacementSlug(id: nil, slug: entry.sourceIdentifier),
                   repDBBySlug[replacement]?.count == 1 {
                    return false
                }
                guard !Self.isRetiredNativeDuplicate(entry) else {
                    return false
                }
                guard entry.source != .athlthCatalog ||
                      !Self.isRetiredOriginalCoreSlug(entry.sourceIdentifier)
                else {
                    return false
                }
                guard entry.source == .athlthCatalog else {
                    return true
                }
                guard let slug = entry.sourceIdentifier else { return false }
                if Self.featuredNativeExerciseSlugs.contains(slug) {
                    return equivalent(entry).id == entry.id
                }
                guard Self.referencedNativeExerciseSlugs.contains(slug) ||
                      Self.referencedFallbackExerciseSlugs.contains(slug)
                else { return false }
                return equivalent(entry).id == entry.id
            }
        }
        cachedSelectableExercises = resolved
        return resolved
    }

    /// Stable, Norwegian-localized alphabetical ordering for *all* exercise
    /// surfaces, including results filtered by source, muscle or equipment.
    /// Sorting in the store prevents every view render from re-sorting
    /// thousands of translated names. Never change source IDs or saved data.
    func alphabetized(
        _ entries: [ExerciseLibraryEntry]
    ) -> [ExerciseLibraryEntry] {
        synchronizeSearchLanguage()
        synchronizeAlphabetTranslation()
        guard entries.count > 1 else { return entries }
        let locale = ATHLTHExerciseAlphabet.locale
        for entry in entries where cachedAlphabetSortKeys[entry.id] == nil {
            cachedAlphabetSortKeys[entry.id] = localizedExerciseName(entry)
        }
        return entries.sorted { lhs, rhs in
            let left = cachedAlphabetSortKeys[lhs.id] ?? lhs.name
            let right = cachedAlphabetSortKeys[rhs.id] ?? rhs.name
            let comparison = left.compare(
                right,
                options: [.caseInsensitive, .numeric],
                locale: locale
            )
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    func search(
        query: String,
        bodyPart: String? = nil,
        equipment: String? = nil
    ) -> [ExerciseLibraryEntry] {
        synchronizeSearchLanguage()
        synchronizeAlphabetTranslation()
        let cleanQuery = ATHLTHWorkoutLibraryExerciseIndex.normalize(query)

        let request = SearchRequest(query: cleanQuery, bodyPart: bodyPart, equipment: equipment)
        let translationRevision = NorwegianExerciseAutoTranslation.shared.revision
        if let cached = searchMemo.cachedValue(for: request) {
            lastSearchRequest = request
            lastSearchTranslationRevision = translationRevision
            lastSearchResults = cached
            return cached
        }
        let signpost = ATHLTHPerformance.begin("ExerciseSearchProjection")
        defer { ATHLTHPerformance.end("ExerciseSearchProjection", id: signpost) }
        let queryTokens = cleanQuery.split(whereSeparator: { $0.isWhitespace }).map(String.init)

        let selectedBodyPart = bodyPart.flatMap { $0 == "All" ? nil : Self.canonicalMuscleFilter($0) }
        if orderedSelectable == nil { orderedSelectable = alphabetized(selectableExercises) }
        // Filtering a stable alphabetized list preserves order without sorting
        // each keystroke. A stricter token query may reuse the previous subset.
        let candidates: [ExerciseLibraryEntry]
        if let previous = lastSearchRequest,
           previous.bodyPart == bodyPart, previous.equipment == equipment,
           lastSearchTranslationRevision == translationRevision,
           !previous.query.isEmpty,
           previous.query.split(whereSeparator: { $0.isWhitespace }).allSatisfy({ token in
               queryTokens.contains { $0.contains(token) }
           }) {
            candidates = lastSearchResults
        } else {
            candidates = orderedSelectable ?? []
        }
        let equipmentKey = equipment.flatMap { $0 == "All" ? nil : Self.browseEquipmentKey($0) }
        let matches = candidates.filter { entry in
            let matchesBodyPart: Bool
            if let selected = selectedBodyPart {
                let groups: Set<String>
                if let cached = cachedPrimaryFilters[entry.id] {
                    groups = cached
                } else {
                    groups = Set(([entry.bodyPart].compactMap { $0 } + entry.exercise.primaryMuscles)
                        .map { Self.canonicalMuscleFilter($0) })
                    cachedPrimaryFilters[entry.id] = groups
                }
                matchesBodyPart = groups.contains {
                    $0.localizedCaseInsensitiveCompare(selected) == .orderedSame
                }
            } else {
                matchesBodyPart = true
            }

            guard matchesBodyPart else { return false }
            if let equipmentKey {
                let keys: [String]
                if let cached = cachedEquipmentKeys[entry.id] {
                    keys = cached
                } else {
                    keys = Self.browseEquipment(entry).map { Self.browseEquipmentKey($0) }
                    cachedEquipmentKeys[entry.id] = keys
                }
                guard keys.contains(equipmentKey) else { return false }
            }
            let matchesText: Bool
            if cleanQuery.isEmpty {
                matchesText = true
            } else {
                let haystack: String
                if let cached = cachedSearchText[entry.id] {
                    haystack = cached
                } else {
                    haystack = [
                        entry.exercise.searchNames.joined(separator: " "),
                        entry.summary ?? "",
                        entry.bodyPart ?? "",
                        entry.exercise.primaryMuscles.joined(separator: " "),
                        entry.exercise.secondaryMuscles.joined(separator: " "),
                        entry.exercise.equipment.joined(separator: " "),
                        ATHLTHExerciseNameLocalization.norwegianName(for: entry.name),
                        entry.source == .custom ? "" : (NorwegianExerciseText.name(for: entry.sourceIdentifier) ?? ""),
                        Self.browseEquipment(entry)
                            .map(NorwegianExerciseText.equipment)
                            .joined(separator: " "),
                        Self.searchableNorwegianTerms(
                            sourceIdentifier: entry.sourceIdentifier,
                            englishName: entry.name,
                            bodyPart: entry.bodyPart,
                            primaryMuscles: entry.exercise.primaryMuscles
                        )
                    ]
                    .joined(separator: " ")
                    .lowercased()
                    .replacingOccurrences(of: "ø", with: "o")
                    .replacingOccurrences(of: "æ", with: "ae")
                    .folding(options: [.diacriticInsensitive, .caseInsensitive],
                             locale: Locale(identifier: "nb_NO"))
                    .lowercased()
                    cachedSearchText[entry.id] = haystack
                }

                let liveNorwegianName: String
                if let cached = cachedTranslatedSearchNames[entry.id] {
                    liveNorwegianName = cached
                } else {
                    liveNorwegianName = (
                        NorwegianExerciseAutoTranslation.shared.translated(entry.name) ?? ""
                    )
                    .lowercased()
                    .replacingOccurrences(of: "ø", with: "o")
                    .replacingOccurrences(of: "æ", with: "ae")
                    .folding(
                        options: [.diacriticInsensitive, .caseInsensitive],
                        locale: Locale(identifier: "nb_NO")
                    )
                    .lowercased()
                    cachedTranslatedSearchNames[entry.id] = liveNorwegianName
                }
                matchesText = queryTokens.allSatisfy {
                    haystack.contains($0) || liveNorwegianName.contains($0)
                }
            }

            return matchesText
        }
        lastSearchRequest = request
        lastSearchTranslationRevision = translationRevision
        lastSearchResults = matches
        searchMemo.insert(matches, for: request)
        return matches
    }

    func createCustomExercise(
        ownerID: UUID,
        name: String,
        instructions: [String],
        primaryMuscles: [String],
        secondaryMuscles: [String],
        equipment: [String],
        isVisibleOutsideOwnerLibrary: Bool,
        imageData: Data? = nil,
        videoURL: URL? = nil,
        creatorUsername: String? = nil,
        activityCategory: ATHLTHExerciseActivity = .strength,
        assessmentMethod: ATHLTHAssessmentMethod? = nil,
        visibility: ATHLTHExerciseVisibility? = nil,
        coachLoadBasis: ATHLTHStrengthLoadBasis? = nil
    ) -> ExerciseLibraryEntry {
        let exerciseID = UUID()
        let imageURL = imageData.flatMap {
            try? saveCustomImageData($0, exerciseID: exerciseID)
        }

        var exercise = Exercise(
            id: exerciseID,
            origin: .custom,
            ownerID: ownerID,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            instructions: instructions.cleanExerciseStrings,
            primaryMuscles: primaryMuscles.cleanExerciseStrings,
            secondaryMuscles: secondaryMuscles.cleanExerciseStrings,
            equipment: equipment.cleanExerciseStrings,
            imageURL: imageURL,
            isVisibleOutsideOwnerLibrary: isVisibleOutsideOwnerLibrary,
            videoURL: videoURL
        )
        exercise.activityCategory = activityCategory
        exercise.coachLoadBasis = activityCategory == .strength ? coachLoadBasis : nil
        exercise.assessmentMethod = assessmentMethod.flatMap {
            ATHLTHAssessmentMethod.available(for: activityCategory).contains($0)
                ? $0 : nil
        }
        exercise.visibility = visibility ?? (
            isVisibleOutsideOwnerLibrary ? .friends : .privateOnly
        )
        exercise.originalCreatorID = ownerID
        exercise.originalExerciseID = exerciseID
        let name = creatorUsername?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        if let name, !name.isEmpty {
            exercise.originalCreatorUsername = String(name.prefix(40))
        }

        let entry = ExerciseLibraryEntry(
            id: exercise.id,
            exercise: exercise,
            source: .custom,
            sourceIdentifier: nil,
            summary: nil,
            tips: [],
            category: "custom",
            difficulty: nil,
            bodyPart: primaryMuscles.cleanExerciseStrings.first,
            imageStartURL: imageURL,
            imagePeakURL: nil
        )

        customExercises.append(entry)
        customExercises.sort {
            $0.canonicalName.localizedCaseInsensitiveCompare($1.canonicalName) == .orderedAscending
        }
        invalidateDerivedCaches()
        persistCustomExercises()
        return entry
    }

    /// Import only when an athlete explicitly taps "Add to my exercises".
    /// The receiving account owns its private copy; local media and remote
    /// access tokens from the sender never cross the account boundary.
    @discardableResult
    func importSharedExercise(
        _ source: ExerciseSnapshot,
        ownerID: UUID,
        sourceExerciseID: UUID? = nil,
        sharedByUsername: String? = nil,
        originalCreatorID: UUID? = nil,
        originalCreatorUsername: String? = nil,
        originalExerciseID: UUID? = nil,
        marketplaceVersion: Int? = nil,
        replaceExistingVersion: Bool = false
    ) -> ExerciseLibraryEntry? {
        guard accountID == ownerID,
              let safe = ATHLTHExerciseReferenceResolver.safeImportedSnapshot(
                source, fallbackTitle: source.name
              ) else { return nil }

        let importedSourceID = originalExerciseID ?? sourceExerciseID
        if let importedSourceID,
           let existing = customExercises.first(where: {
               $0.exercise.sharedSourceExerciseID == importedSourceID &&
               $0.exercise.ownerID == ownerID &&
               $0.exercise.originalCreatorID == originalCreatorID
           }) {
            guard replaceExistingVersion, let marketplaceVersion else { return existing }
            // Explicit replacement retains local UUID and recorded training history.
            var updated = existing.exercise
            updated.name = ATHLTHExerciseNamePolicy.collidesWithCatalog(safe.name, library: self) ? existing.exercise.name : safe.name
            updated.instructions = safe.instructions
            updated.primaryMuscles = safe.primaryMuscles
            updated.secondaryMuscles = safe.secondaryMuscles ?? []
            updated.equipment = safe.equipment
            updated.activityCategory = safe.activityCategory ?? updated.activityCategory
            updated.marketplaceVersion = marketplaceVersion
            updateCustomExercise(updated)
            return customExercises.first(where: { $0.id == updated.id })
        }

        // Different custom exercises may share the same display name.
        // Their immutable source UUID and original creator identify them.
        // Only collision with the built-in catalog requires a renamed copy.
        var localName = safe.name
        if ATHLTHExerciseNamePolicy.collidesWithCatalog(
            localName, library: self
        ) {
            let suffix = ATHLTHLocalization.choose(
                english: " (shared copy)", norwegian: " (delt kopi)"
            )
            localName = safe.name + suffix
            var counter = 2
            while ATHLTHExerciseNamePolicy.collidesWithCatalog(
                localName, library: self
            ) {
                localName = safe.name + suffix + " \(counter)"
                counter += 1
            }
        }

        let imported = createCustomExercise(
            ownerID: ownerID, name: localName,
            instructions: safe.instructions,
            primaryMuscles: safe.primaryMuscles,
            secondaryMuscles: safe.secondaryMuscles ?? [],
            equipment: safe.equipment,
            isVisibleOutsideOwnerLibrary: false,
            activityCategory: safe.activityCategory ?? .strength,
            assessmentMethod: safe.assessmentMethod
        )
        var owned = imported.exercise
        owned.sharedSourceExerciseID = originalExerciseID ?? sourceExerciseID
        owned.originalCreatorID = originalCreatorID
        owned.originalExerciseID = originalExerciseID ?? sourceExerciseID
        owned.marketplaceVersion = marketplaceVersion
        let creator = originalCreatorUsername?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        owned.originalCreatorUsername = creator?.isEmpty == false
            ? String(creator!.prefix(40)) : nil
        // Store the sender's public username as a small local provenance
        // label. Never copy personal identifiers or sender-owned media.
        let cleanedUsername = sharedByUsername?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        if let cleanedUsername, !cleanedUsername.isEmpty {
            owned.sharedByUsername = String(cleanedUsername.prefix(40))
        }
        updateCustomExercise(owned)
        return customExercises.first(where: { $0.id == owned.id }) ?? imported
    }

    func updateCustomExercise(_ exercise: Exercise) {
        guard let accountID,
              exercise.origin == .custom,
              exercise.ownerID == accountID,
              customExercises.contains(where: {
                  $0.id == exercise.id &&
                  $0.source == .custom &&
                  $0.exercise.ownerID == accountID
              })
        else { return }

        let entry = ExerciseLibraryEntry(
            id: exercise.id,
            exercise: exercise,
            source: .custom,
            sourceIdentifier: nil,
            summary: nil,
            tips: [],
            category: "custom",
            difficulty: nil,
            bodyPart: exercise.primaryMuscles.first,
            imageStartURL: exercise.imageURL,
            imagePeakURL: nil
        )

        if let index = customExercises.firstIndex(where: { $0.id == exercise.id }) {
            customExercises[index] = entry
        }

        customExercises.sort {
            $0.canonicalName.localizedCaseInsensitiveCompare($1.canonicalName) == .orderedAscending
        }
        invalidateDerivedCaches()
        persistCustomExercises()
    }

    var libraryOwnerID: UUID? { accountID }

    /// Exercises that came from the account, changed or made on another phone.
    func storeAccountCopies(_ exercises: [Exercise]) {
        let own = exercises.filter { $0.origin == .custom && $0.ownerID == accountID && accountID != nil }
        guard !own.isEmpty else { return }
        let ids = Set(own.map(\.id))
        customExercises.removeAll { ids.contains($0.id) }
        customExercises += own.map { exercise in
            ExerciseLibraryEntry(
                id: exercise.id,
                exercise: exercise,
                source: .custom,
                sourceIdentifier: nil,
                summary: nil,
                tips: [],
                category: "custom",
                difficulty: nil,
                bodyPart: exercise.primaryMuscles.first,
                imageStartURL: exercise.imageURL,
                imagePeakURL: nil
            )
        }
        customExercises.sort {
            $0.canonicalName.localizedCaseInsensitiveCompare($1.canonicalName) == .orderedAscending
        }
        invalidateDerivedCaches()
        persistCustomExercises()
    }

    func deleteCustomExercise(_ id: UUID) {
        // Never mutate another account's private exercise through a stale
        // library selection after switching users.
        guard let owned = customExercises.first(where: {
            $0.id == id && $0.source == .custom &&
            $0.exercise.ownerID == accountID && accountID != nil
        }) else { return }
        if let entry = customExercises.first(where: { $0.id == owned.id }),
           let imageURL = entry.exercise.imageURL,
           imageURL.isFileURL {
            try? FileManager.default.removeItem(at: imageURL)
        }

        let videoURL = customExercises.first(where: { $0.id == id })?.exercise.videoURL
        customExercises.removeAll { $0.id == id }
        if let accountID { ATHLTHAccountLibraryDeletions.record(.exercise, id, userID: accountID) }
        ExerciseStudioVideoStorage.discardOwnedVideo(videoURL)
        invalidateDerivedCaches()
        persistCustomExercises()
    }


    // Original artwork is indexed once by immutable source ID, never a translated name.
    private static let originalArtworkIndex: [String: URL] = {
        guard let root = Bundle.main.url(forResource: "ATHLTHExerciseArtwork", withExtension: "bundle"),
              let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [:] }
        return Dictionary(uniqueKeysWithValues: files.filter { $0.pathExtension == "webp" }.map { ($0.lastPathComponent, $0) })
    }()

    static func originalArtworkPair(
        for sourceID: String, in index: [String: URL]
    ) -> (start: URL, middle: URL?, peak: URL)? {
        guard !sourceID.isEmpty, sourceID.utf8.allSatisfy({
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45
        }) else { return nil }

        // Preserve exercise identity and use dedicated artwork whenever a
        // complete pair exists. The removed machine calf-raise files were
        // byte-for-byte identical to the standing calf-raise sequence.
        func pair(_ artworkID: String) -> (start: URL, middle: URL?, peak: URL)? {
            guard let start = index[artworkID + "-start.webp"],
                  let peak = index[artworkID + "-peak.webp"],
                  start != peak else { return nil }
            let middle = index[artworkID + "-mid.webp"]
            return (start, middle == start || middle == peak ? nil : middle, peak)
        }
        if let exact = pair(sourceID) { return exact }
        if sourceID == "machine-calf-raise" { return pair("standing-calf-raise") }
        return nil
    }

    // Some canonical RepDB records have the same movement in the built-in catalog.
    private static let repDBArtworkAliases: [String: String] = [
        "ski-erg": "athlth:skierg",
        "sled-push": "athlth:sled-push",
        "rowing-machine": "athlth:rowing",
        "wall-ball": "athlth:wall-ball",
        "cable-curl": "athlth-native-cable-curl",
        "chin-ups": "athlth-native-chin-up",
        "skull-crusher": "athlth-native-skullcrusher",
        "leg-curl": "athlth-native-leg-curl"
    ]

    static func repDBArtworkPair(
        for sourceID: String, in index: [String: URL]
    ) -> (start: URL, middle: URL?, peak: URL)? {
        if let artwork = originalArtworkPair(for: sourceID, in: index) {
            return artwork
        }
        guard let alias = repDBArtworkAliases[sourceID] else { return nil }
        return nativeArtworkPair(for: alias, in: index)
    }

    static func nativeArtworkPair(
        for sourceID: String, in index: [String: URL]
    ) -> (start: URL, middle: URL?, peak: URL)? {
        if sourceID.hasPrefix("athlth:") {
            let artworkID = "athlth-" + String(sourceID.dropFirst("athlth:".count))
            return originalArtworkPair(for: artworkID, in: index)
        }
        if let artwork = originalArtworkPair(for: sourceID, in: index) {
            return artwork
        }
        switch sourceID {
        case "athlth-native-treadmill-walking":
            return originalArtworkPair(for: "incline-treadmill-walk", in: index)
        case "athlth-native-hill-running", "athlth-native-stair-running":
            return originalArtworkPair(for: "running", in: index)
        case "athlth-native-hill-walking", "athlth-native-stair-walking":
            return originalArtworkPair(for: "walking", in: index)
        case "athlth-native-v-ups":
            return originalArtworkPair(for: "v-ups", in: index)
        case "athlth-native-test-bodyweight-squat":
            return originalArtworkPair(for: "bodyweight-squat", in: index)
        case "athlth-native-lying-leg-curl":
            return originalArtworkPair(for: "leg-curl", in: index)
                ?? originalArtworkPair(for: "athlth-native-leg-curl", in: index)
        case "athlth-native-back-extension":
            return originalArtworkPair(for: "back-extension", in: index)
        case "athlth-native-walking-lunge":
            return originalArtworkPair(for: "walking-lunge", in: index)
        case "athlth-native-back-squat":
            return originalArtworkPair(for: "squat", in: index)
        case "athlth-native-goblet-squat":
            return originalArtworkPair(for: "db-goblet-squat", in: index)
        case "athlth-native-chest-supported-row":
            return originalArtworkPair(for: "chest-supported-db-row", in: index)
        case "athlth-native-overhead-triceps-extension":
            return originalArtworkPair(for: "overhead-tricep-extension", in: index)
        default:
            guard let canonical = ATHLTHExerciseReferenceResolver.reviewedReplacementSlug(id: nil, slug: sourceID) else {
                return nil
            }
            return originalArtworkPair(for: canonical, in: index)
        }
    }

    static func originalArtworkMiddleURL(for entry: ExerciseLibraryEntry) -> URL? {
        guard let sourceID = entry.sourceIdentifier else { return nil }
        switch entry.source {
        case .repDB:
            return repDBArtworkPair(for: sourceID, in: originalArtworkIndex)?.middle
        case .athlthCatalog:
            return nativeArtworkPair(for: sourceID, in: originalArtworkIndex)?.middle
        default:
            return nil
        }
    }

    private func mapRepDB(_ source: RepDBExercise) -> ExerciseLibraryEntry {
        let originalArt = Self.repDBArtworkPair(for: source.id, in: Self.originalArtworkIndex)
        let startURL = source.images?.flat?.start
            .flatMap { URL(string: $0, relativeTo: imageBaseURL)?.absoluteURL }
        let peakURL = source.images?.flat?.peak
            .flatMap { URL(string: $0, relativeTo: imageBaseURL)?.absoluteURL }
        let mainURL = source.images?.flat?.main
            .flatMap { URL(string: $0, relativeTo: imageBaseURL)?.absoluteURL }

        let imageURL = originalArt?.start ?? startURL ?? mainURL ?? peakURL
        let equipment = source.equipment.map { [$0.humanizedRepDB] } ?? []

        let primaryMuscles =
            resolvedRepDBPrimaryMuscles(
                source
            )

        let exercise = Exercise(
            id: Self.stableUUID(for: "repdb:\(source.id)"),
            origin: .publicCatalog,
            ownerID: nil,
            name: source.nameEnglish,
            instructions: source.instructionsEnglish ?? [],
            primaryMuscles: primaryMuscles,
            secondaryMuscles: (source.secondaryMuscles ?? []).map(\.humanizedRepDB),
            equipment: equipment,
            imageURL: imageURL,
            isVisibleOutsideOwnerLibrary: true
        )

        return ExerciseLibraryEntry(
            id: exercise.id,
            exercise: exercise,
            source: .repDB,
            sourceIdentifier: source.id,
            summary: source.descriptionEnglish,
            tips: source.tipsEnglish ?? [],
            category: source.category?.humanizedRepDB,
            difficulty: source.difficulty?.humanizedRepDB,
            bodyPart: source.bodyPart?.humanizedRepDB,
            imageStartURL:
                originalArt?.start ?? bundledRepDBImageURL(source.images?.flat?.start)
                ?? bundledRepDBImageURL(source.images?.flat?.main)
                ?? startURL ?? mainURL,
            imagePeakURL:
                originalArt?.peak ?? bundledRepDBImageURL(source.images?.flat?.peak)
                ?? peakURL,
            catalogTrainingUses: source.goals ?? []
        )
    }

    private func resolvedRepDBPrimaryMuscles(
        _ source: RepDBExercise
    ) -> [String] {
        let supplied =
            (source.primaryMuscles ?? [])
                .map(\.humanizedRepDB)
                .filter {
                    !$0.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty
                }

        if !supplied.isEmpty {
            return supplied
        }

        guard let bodyPart =
                source.bodyPart?
                    .humanizedRepDB
                    .lowercased()
        else {
            return []
        }

        switch bodyPart {
        case "chest":
            return ["Chest"]
        case "back":
            return ["Back"]
        case "shoulders":
            return ["Shoulders"]
        case "upper arms":
            // An upper-arm exercise does not train both muscles equally.
            // Avoid labeling a triceps movement as a biceps exercise.
            let name = source.nameEnglish.lowercased()
            if name.contains("tricep") || name.contains("pushdown") ||
                name.contains("push-down") || name.contains("extension") {
                return ["Triceps"]
            }
            if name.contains("bicep") || name.contains("curl") ||
                name.contains("preacher") || name.contains("hammer") {
                return ["Biceps"]
            }
            return ["Upper Arms"]
        case "lower arms":
            return ["Forearms"]
        case "core", "waist":
            return ["Core"]
        case "upper legs":
            return ["Quads", "Hamstrings", "Glutes"]
        case "lower legs":
            return ["Calves"]
        default:
            return []
        }
    }

    /// Preserve a custom exercise's UUID when replacing its artwork.
    func updateCustomImageData(_ data: Data, for exerciseID: UUID) throws -> URL {
        guard customExercises.contains(where: { $0.id == exerciseID }) else {
            throw ExerciseLibraryError.storageUnavailable
        }
        return try saveCustomImageData(data, exerciseID: exerciseID)
    }

    func saveCustomImageData(
        _ data: Data,
        exerciseID: UUID
    ) throws -> URL {
        guard let directory = Self.customMediaDirectory else {
            throw ExerciseLibraryError.storageUnavailable
        }

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        let url = directory
            .appendingPathComponent(exerciseID.uuidString)
            .appendingPathExtension("image")

        try data.write(to: url, options: .atomic)
        return url
    }

    private func bundledRepDBImageURL(_ relativePath: String?) -> URL? {
        guard let relativePath,
              relativePath.hasPrefix("images/flat/"),
              relativePath.hasSuffix(".webp"),
              !relativePath.split(separator: "/").contains(".."),
              let root = Self.bundledRepDBRoot else { return nil }
        let url = root.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func loadBundledRepDB() {
        let signpost = ATHLTHPerformance.begin("RepDBBundledDecode")
        defer { ATHLTHPerformance.end("RepDBBundledDecode", id: signpost) }
        guard let root = Self.bundledRepDBRoot,
              let data = try? Data(contentsOf: root.appendingPathComponent("exercises.json")),
              let dataset = try? JSONDecoder().decode(RepDBDataset.self, from: data) else {
            return
        }
        let bundled = dataset.exercises.map(mapRepDB)
        guard bundled.count >= 400,
              Set(bundled.map(\.id)).count == bundled.count else { return }
        repDBExercises = bundled
        repDBExpectedCount = dataset.count ?? bundled.count
        lastUpdated = Date()
        invalidateDerivedCaches()
    }

    private func loadCachedRepDB() {
        guard let url = Self.repDBCacheURL,
              let data = try? Data(contentsOf: url),
              let dataset = try? JSONDecoder().decode(
                  RepDBDataset.self,
                  from: data
              )
        else {
            return
        }

        let restored = dataset.exercises.map(mapRepDB)
        // Do not promote an old broken/partial cache to a usable catalog.
        guard restored.count >= max(400, repDBExercises.count),
              Set(restored.map(\.id)).count == restored.count else { return }
        repDBExercises = restored
        repDBExpectedCount = dataset.count ?? restored.count
        invalidateDerivedCaches()

        if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]) {
            lastUpdated = values.contentModificationDate
        }
    }

    private func persistRepDBCache(_ data: Data) async {
        guard let url = Self.repDBCacheURL else { return }
        // Writing the downloaded dataset should not stall the main thread
        // during a Train navigation or an exercise picker presentation.
        await Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            } catch {
                // The bundled offline catalog remains available on disk.
            }
        }.value
    }

    private func loadCustomExercises() {
        guard let accountID else { return }
        let decoded: [Exercise]
        if let stored = AccountLocalStorage.read([Exercise].self, name: "exerciseLibrary", userID: accountID) {
            decoded = stored
        } else if let url = Self.customExercisesURL,
                  let data = try? Data(contentsOf: url),
                  let legacy = try? JSONDecoder().decode([Exercise].self, from: data) {
            // The legacy file contains owner IDs. Only migrate this account's records.
            decoded = legacy.filter {
                $0.ownerID == accountID && $0.origin == .custom
            }
            AccountLocalStorage.write(decoded, name: "exerciseLibrary", userID: accountID)
        } else {
            decoded = []
        }

        // A persisted account payload is not an authorization source.
        // Reject records with foreign owners or catalog origins even when
        // the file is accidentally copied between account namespaces.
        customExercises = decoded.filter { exercise in
            exercise.origin == .custom && exercise.ownerID == accountID
        }.map { exercise in
            ExerciseLibraryEntry(
                id: exercise.id,
                exercise: exercise,
                source: .custom,
                sourceIdentifier: nil,
                summary: nil,
                tips: [],
                category: "custom",
                difficulty: nil,
                bodyPart: exercise.primaryMuscles.first,
                imageStartURL: exercise.imageURL,
                imagePeakURL: nil
            )
        }
        invalidateDerivedCaches()
    }

    private func persistCustomExercises() {
        guard let accountID else { return }
        AccountLocalStorage.write(customExercises.map(\.exercise), name: "exerciseLibrary", userID: accountID)
        ATHLTHTrainingDataChangeSignal.post(userID: accountID)
    }


    /// Curated ATHLTH exercises are bundled with the app and always work offline.
    /// Stable identifiers must never change: plans and workout history refer to them.
    private struct NativeExerciseSeed {
        let slug: String
        let name: String
        let norwegianName: String
        let primary: String
        let secondary: [String]
        let equipment: [String]
        let englishInstruction: String
        let norwegianInstruction: String
    }

    private static let weightedPlankEnglishInstructions = [
        "Place your forearms on the floor with your elbows directly under your shoulders.",
        "Extend your legs into a straight forearm plank. Have a partner place a light weight plate securely on your upper to mid-back, away from your neck and lower back.",
        "Brace your abdomen and glutes, keep your neck neutral and breathe steadily while holding your body in a straight line.",
        "Have your partner remove the plate before lowering your knees to the floor."
    ]
    private static let weightedPlankNorwegianInstructions = [
        "Plasser underarmene i gulvet med albuene rett under skuldrene.",
        "Strekk beina ut i en strak planke. Be en treningspartner plassere en lett vektskive stabilt på øvre til midtre del av ryggen, unna nakken og korsryggen.",
        "Stram magen og setet, hold nakken nøytral og pust rolig mens kroppen holdes i en rett linje.",
        "Be treningspartneren fjerne vektskiven før du senker knærne i gulvet."
    ]
    private static let coreCollectionTips: [String: (english: String, norwegian: String)] = [
        "cable-curl": ("Keep your wrists in line with your forearms.", "Hold håndleddene i forlengelsen av underarmene."),
        "chin-up": ("Keep your legs still and avoid reaching up with your chin.", "Hold beina i ro og unngå å strekke haka opp mot stanga."),
        "dumbbell-row": ("Keep your chest angled toward the floor throughout the pull.", "La brystet peke skrått mot gulvet gjennom hele draget."),
        "skullcrusher": ("Choose a load you can lower slowly through the full movement.", "Velg en vekt du kan senke rolig gjennom hele bevegelsen."),
        "leg-curl": ("The pictures show a lying leg curl. For the seated version, secure your thighs with the thigh pad before you start.", "Bildene viser liggende lårcurl. Ved sittende lårcurl fester du lårene med lårputen før du starter."),
        "lateral-raise-unspecified": ("Lead with your elbows and keep your torso still.", "La albuene lede løftet og hold overkroppen i ro."),
        "power-clean": ("Practise the catch with a light bar before adding weight.", "Øv på mottaket med en lett stang før du legger på vekt."),
        "weighted-plank": ("Start with a light plate and have a partner remove it before you lower your knees.", "Start med en lett vektskive og be en treningspartner fjerne den før du senker knærne."),
        "tabletop-sit-up": ("Lift only as far as you can keep your shins steady without swinging.", "Løft bare så langt at du kan holde leggene i ro uten å ta sats."),
        "v-ups": ("Bend your knees slightly if needed and avoid jerking your neck.", "Bøy knærne litt ved behov og unngå rykk i nakken."),
        "weighted-v-ups": ("Master unweighted V-ups first and start with a light plate.", "Mestre V-ups uten vekt først og start med en lett vektskive."),
        "garhammer-raise": ("Keep the knee angle fixed; avoid momentum.", "Hold knevinkelen stabil og unngå sving."),
        "face-away-cable-crunch": ("Choose a load that allows controlled spinal flexion.", "Velg en belastning som tillater kontrollert ryggfleksjon."),
        "ab-mat-crunch": ("Keep a small gap between chin and chest.", "Hold litt avstand mellom hake og bryst."),
        "plank-pull-through": ("Widen your stance if your hips rotate.", "Øk avstanden mellom føttene hvis hoftene roterer."),
        "weighted-decline-crunch": ("Start with a light plate and a shallow decline.", "Start med lett vektskive og liten benkvinkel."),
        "up-down-carry": ("Use a light overhead weight and avoid leaning sideways.", "Bruk lett vekt over hodet og unngå sideveis lening."),
        "reverse-crunch-with-lift": ("Think of lifting the pelvis rather than throwing the knees.", "Tenk på å løfte bekkenet fremfor å kaste knærne opp."),
        "short-side-plank": ("Keep the supporting shoulder away from your ear.", "Hold støtteskulderen unna øret."),
        "copenhagen-plank-leg-raise": ("Begin with knee support if the long lever is too demanding.", "Start med støtte under kneet hvis strak beinvariant er for krevende."),
        "ab-mat-reverse-crunch": ("Use a small controlled range rather than momentum.", "Bruk et lite kontrollert utslag fremfor svingmoment."),
        "hanging-oblique-knee-raise": ("Alternate sides evenly and avoid twisting through momentum.", "Fordel sidene likt og unngå rotasjon med svingmoment."),
        "trx-pike": ("Press firmly into the floor and keep your shoulders active.", "Press hendene godt i gulvet og hold skuldrene aktive."),
        "trx-bosu-pike": ("Master the regular TRX pike before adding unstable support.", "Mestre vanlig TRX-pike før du legger til ustabil støtte."),
        "strict-toes-to-bar": ("Reduce the range before sacrificing control.", "Reduser bevegelsesutslaget før du mister kontrollen."),
        "90-degree-crunch": ("Keep your shins still and exhale as you curl up.", "Hold leggene i ro og pust ut når du løfter overkroppen.")
    ]

    private static let coreCollectionNorwegianSummaries: [String: String] = Dictionary(uniqueKeysWithValues: nativeSeeds.filter { coreCollectionNorwegianSteps[$0.slug] != nil }.map { ("athlth-native-" + $0.slug, $0.norwegianInstruction) })

    private static let coreCollectionEnglishSteps: [String: [String]] = [
        "cable-curl": ["Set the pulley low and take an underhand grip on the handle. Step back until the cable is taut.", "Keep your upper arms close to your sides and bend your elbows to bring the handle up.", "Lower the handle slowly until your arms are nearly straight."],
        "chin-up": ["Grip the bar with your palms facing you and your hands about shoulder-width apart. Start with your arms extended.", "Pull your elbows down toward your ribs until your chin clears the bar.", "Lower yourself under control until your arms are extended again."],
        "dumbbell-row": ["Hold one dumbbell, take a staggered stance and hinge at your hips. Support yourself with your free hand on your front thigh or a bench.", "Pull your elbow toward your hip and bring the dumbbell toward your lower ribs.", "Lower the dumbbell slowly until your arm is extended. Repeat on the other side."],
        "skullcrusher": ["Lie on a flat bench with both feet planted. Hold the bar above your shoulders with both hands and your arms extended.", "Bend your elbows and lower the bar toward the top of your head. Keep your upper arms nearly still.", "Straighten your elbows to return the bar above your shoulders."],
        "leg-curl": ["Adjust the machine so your knees line up with the pivot and the moving pad rests just above your ankles.", "Bend your knees to move the pad. On a lying machine, lift your heels toward your glutes while keeping your hips against the bench.", "Straighten your legs slowly until you reach the start position."],
        "lateral-raise-unspecified": ["Stand upright with your arms by your sides and a slight bend in your elbows. Use the resistance specified in the workout, if any.", "Raise your arms out to the sides to roughly shoulder height, keeping your shoulders relaxed.", "Lower your arms slowly to your sides."],
        "power-clean": ["Set up with the bar over your midfoot. Grip it just outside your legs, brace your trunk and keep your arms straight.", "Push through the floor and keep the bar close. Extend your hips and knees quickly once the bar passes your knees.", "Move under the bar and catch it across the front of your shoulders with high elbows and your knees slightly bent. Stand tall to finish."],
        "tabletop-sit-up": ["Lie on your back with your hips and knees bent about 90 degrees and your shins parallel to the floor.", "Cross your arms over your chest and raise your torso while keeping your legs steady and your feet in the air.", "Lower your torso slowly to the floor before the next repetition."],
        "v-ups": ["Lie on your back with legs extended and arms overhead.","Raise your torso and legs together, reaching toward your feet.","Lower slowly to the starting position without swinging."],
        "weighted-v-ups": ["Lie on your back holding a light weight securely in both hands above your chest, legs extended.","Raise your torso and straight legs together, reaching the weight toward your feet.","Lower both slowly without swinging or letting the weight pull your shoulders back."],
        "90-degree-crunch": ["Lie on your back with hips and knees bent to 90 degrees, shins parallel to the floor.","Exhale and curl your shoulder blades off the floor while keeping your legs still.","Lower slowly without pulling on your neck or swinging your legs."],
        "hanging-oblique-knee-raise": ["Hang with active shoulders and bend your knees.","Curl your knees toward one side of your chest without swinging.","Lower slowly and alternate sides."],
        "trx-pike": ["Place both feet in the straps and start in a high plank.","Raise your hips toward the ceiling with legs nearly straight.","Lower into plank without letting your lower back sag."],
        "trx-bosu-pike": ["Set the BOSU dome up on a nonslip floor and place hands on the dome, feet in the straps.","Establish a stable high plank before lifting your hips with nearly straight legs.","Lower slowly, keeping the BOSU stable; stop if balance is lost."],
        "strict-toes-to-bar": ["Hang from a secure bar with active shoulders and straight legs.","Curl your pelvis and lift your legs until your toes reach the bar near your hands.","Lower under control to a full hang without swinging; use a smaller range if necessary."],
        "up-down-carry": ["Hold one light kettlebell overhead and another at your side.","Walk slowly with ribs over pelvis and shoulders stable.","Lower the weights safely and switch sides."],
        "reverse-crunch-with-lift": ["Lie on your back with knees bent above hips.","Curl the pelvis off the floor, lifting knees toward the chest.","Lower the pelvis slowly without swinging the legs."],
        "short-side-plank": ["Lie on your side with knees bent and elbow below shoulder.","Lift hips until shoulders, hips and knees align.","Breathe steadily, lower and repeat on the other side."],
        "copenhagen-plank-leg-raise": ["Support the upper leg on a padded stable bench and forearm on the floor.","Lift hips into a straight side plank.","Raise the lower leg toward the bench, then lower it slowly."],
        "ab-mat-reverse-crunch": ["Lie with the mat supporting the lower back and knees bent.","Draw knees toward the chest by curling the pelvis.","Lower slowly without swinging or forcing the back into extension."],
        "garhammer-raise": ["Hang securely with knees bent and shoulders active.","Curl your pelvis toward your ribs, lifting the knees without swinging.","Lower slowly to the starting position."],
        "face-away-cable-crunch": ["Kneel facing away from the high pulley and hold the rope near your shoulders.","Curl your ribs toward your pelvis without pulling with your arms.","Return slowly without forcing your lower back into extension."],
        "ab-mat-crunch": ["Lie with the mat supporting your lower back and knees bent.","Curl your shoulder blades off the floor while exhaling.","Lower slowly; avoid pulling on your neck."],
        "plank-pull-through": ["Start in a high plank with feet apart and a light dumbbell beside one hand.","Reach under your chest with the opposite hand and drag the weight across.","Alternate sides while keeping your hips level."],
        "weighted-decline-crunch": ["Secure your feet on a decline bench and hold a light plate against your chest.","Curl your ribcage toward your pelvis without sitting fully upright.","Lower slowly and avoid jerking or pulling with your hips."]
    ]
    private static let coreCollectionNorwegianSteps: [String: [String]] = [
        "cable-curl": ["Sett trinsen lavt og ta underhåndsgrep om håndtaket. Gå litt bakover til kabelen er stram.", "Hold overarmene inntil kroppen og bøy albuene for å løfte håndtaket.", "Senk håndtaket rolig til armene er nesten strake."],
        "chin-up": ["Grip stangen med håndflatene mot deg og hendene omtrent i skulderbredde. Start med strake armer.", "Trekk albuene ned mot ribbeina til haken kommer over stangen.", "Senk deg kontrollert til armene er strake igjen."],
        "dumbbell-row": ["Hold én manual, sett den ene foten foran den andre og bøy i hoftene. Støtt den frie hånden på fremre lår eller en benk.", "Trekk albuen mot hofta og før manualen opp mot de nederste ribbeina.", "Senk manualen rolig til armen er strak. Gjenta på motsatt side."],
        "skullcrusher": ["Legg deg på en flat benk med begge føttene i gulvet. Hold stangen over skuldrene med begge hender og strake armer.", "Bøy albuene og senk stangen mot toppen av hodet. Hold overarmene mest mulig i ro.", "Strekk albuene og før stangen tilbake over skuldrene."],
        "leg-curl": ["Juster apparatet slik at knærne er på linje med dreiepunktet og den bevegelige puten ligger like over anklene.", "Bøy knærne for å flytte puten. På et liggende apparat trekker du hælene mot setet og holder hoftene mot benken.", "Strekk beina rolig ut til startposisjonen."],
        "lateral-raise-unspecified": ["Stå oppreist med armene langs siden og lett bøy i albuene. Bruk motstanden som eventuelt er angitt i økta.", "Løft armene ut til omtrent skulderhøyde og la skuldrene være avslappet.", "Senk armene rolig tilbake langs siden."],
        "power-clean": ["Start med stangen over midtfoten. Grip stangen like utenfor beina, spenn magen og hold armene strake.", "Skyv fra gulvet og hold stangen tett på kroppen. Strekk hofter og knær raskt når stangen har passert knærne.", "Gå under stangen og ta den imot foran på skuldrene med høye albuer og lett bøy i knærne. Reis deg helt opp."],
        "tabletop-sit-up": ["Ligg på ryggen med hofter og knær bøyd omtrent 90 grader og leggene vannrett.", "Kryss armene over brystet og løft overkroppen mens beina holdes i ro og føttene er i lufta.", "Senk overkroppen rolig helt ned før neste repetisjon."],
        "v-ups": ["Ligg på ryggen med strake bein og armene over hodet.","Løft overkroppen og beina samtidig og strekk hendene mot føttene.","Senk kontrollert tilbake uten svingmoment."],
        "weighted-v-ups": ["Ligg på ryggen med en lett vekt i begge hender over brystet og strake bein.","Løft overkroppen og beina samtidig og før vekten mot føttene.","Senk begge kontrollert uten sving eller at vekten trekker skuldrene bakover."],
        "90-degree-crunch": ["Ligg på ryggen med hofter og knær bøyd 90 grader og leggene parallelle med gulvet.","Pust ut og løft skulderbladene fra gulvet mens beina holdes i ro.","Senk rolig uten å dra i nakken eller svinge beina."],
        "hanging-oblique-knee-raise": ["Heng med aktive skuldre og bøy knærne.","Rull knærne skrått mot én side av brystet uten å svinge.","Senk rolig og bytt side."],
        "trx-pike": ["Plasser begge føttene i slyngene og start i høy planke.","Løft hoftene mot taket med nesten strake bein.","Senk tilbake til planke uten å svaie i korsryggen."],
        "trx-bosu-pike": ["Plasser BOSU med kuppelen opp på sklisikkert gulv, hendene på kuppelen og føttene i slyngene.","Finn en stabil høy planke før du løfter hoftene med nesten strake bein.","Senk kontrollert og hold BOSU stabil; stopp hvis du mister balansen."],
        "strict-toes-to-bar": ["Heng fra en sikker stang med aktive skuldre og strake bein.","Rull bekkenet og løft beina til tærne når stangen nær hendene.","Senk kontrollert til fullt heng uten sving; bruk kortere utslag ved behov."],
        "up-down-carry": ["Hold én lett kettlebell over hodet og én langs siden.","Gå rolig med ribbeina over bekkenet og stabile skuldre.","Senk vektene kontrollert og bytt side."],
        "reverse-crunch-with-lift": ["Ligg på ryggen med bøyde knær over hoftene.","Rull bekkenet opp fra gulvet og før knærne mot brystet.","Senk bekkenet rolig uten å svinge beina."],
        "short-side-plank": ["Ligg på siden med bøyde knær og albuen under skulderen.","Løft hoften til skuldre, hofter og knær er på linje.","Pust rolig, senk og gjenta på motsatt side."],
        "copenhagen-plank-leg-raise": ["Støtt øverste bein på en stabil polstret benk og underarmen i gulvet.","Løft hoften til en strak sideplanke.","Løft nederste bein mot benken og senk rolig."],
        "ab-mat-reverse-crunch": ["Ligg med matten under korsryggen og bøyde knær.","Før knærne mot brystet ved å rulle bekkenet.","Senk rolig uten sving eller tvungen svai."],
        "garhammer-raise": ["Heng stødig med bøyde knær og aktive skuldre.","Rull bekkenet mot ribbeina og løft knærne uten sving.","Senk rolig tilbake."],
        "face-away-cable-crunch": ["Stå på knærne med ryggen mot høyt kabeltrekk og hold tauet ved skuldrene.","Rull ribbeina mot bekkenet uten å dra med armene.","Returner rolig uten å tvinge korsryggen i svai."],
        "ab-mat-crunch": ["Ligg med matten under korsryggen og bøyde knær.","Løft skulderbladene fra gulvet mens du puster ut.","Senk rolig uten å dra i nakken."],
        "plank-pull-through": ["Start i høy planke med brede føtter og en lett manual ved én hånd.","Trekk manualen under brystet med motsatt hånd.","Bytt side og hold hoftene stabile."],
        "weighted-decline-crunch": ["Fest føttene på en skråbenk og hold en lett vektskive mot brystet.","Rull ribbeina mot bekkenet uten å sette deg helt opp.","Senk rolig uten rykk eller kraftig hoftebevegelse."]
    ]
    private static let coreCollectionDifficulty: [String: String] = [
        "v-ups": "Intermediate",
        "weighted-v-ups": "Advanced",
        "90-degree-crunch": "Beginner",
        "hanging-oblique-knee-raise": "Intermediate",
        "trx-pike": "Advanced",
        "trx-bosu-pike": "Advanced",
        "strict-toes-to-bar": "Advanced",
        "up-down-carry": "Advanced",
        "reverse-crunch-with-lift": "Intermediate",
        "short-side-plank": "Beginner",
        "copenhagen-plank-leg-raise": "Advanced",
        "ab-mat-reverse-crunch": "Intermediate",
        "garhammer-raise": "Advanced",
        "face-away-cable-crunch": "Intermediate",
        "ab-mat-crunch": "Beginner",
        "plank-pull-through": "Intermediate",
        "weighted-decline-crunch": "Advanced"
    ]

    private static let nativeSeeds: [NativeExerciseSeed] = [
            .init(slug: "stair-running", name: "Stair Running", norwegianName: "Løping i trapp",
                  primary: "Full Body", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Run up the stairs with short, controlled steps and land on a stable foot. Walk down calmly to recover.",
                  norwegianInstruction: "Løp opp trappen med korte, kontrollerte steg og sett foten stabilt. Gå rolig ned igjen som pause."),
            .init(slug: "stair-walking", name: "Stair Walking", norwegianName: "Gå i trapp",
                  primary: "Full Body", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Walk up the stairs with an upright posture and a steady rhythm. Use the handrail if you need support.",
                  norwegianInstruction: "Gå opp trappen med oppreist holdning og jevn rytme. Bruk gelenderet om du trenger støtte."),
            .init(slug: "hill-running", name: "Uphill Running", norwegianName: "Løping i bakke",
                  primary: "Full Body", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Run uphill outdoors at a controlled effort with short, quick steps. Choose the incline to match your fitness and workout goal.",
                  norwegianInstruction: "Løp i motbakke ute med kontrollert innsats og korte, raske steg. Velg stigning etter form og mål for økten."),
            .init(slug: "hill-walking", name: "Uphill Walking", norwegianName: "Gå i bakke",
                  primary: "Full Body", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Walk uphill outdoors with an upright posture and a steady rhythm. Choose the incline to match your fitness and workout goal.",
                  norwegianInstruction: "Gå i motbakke ute med oppreist holdning og jevn rytme. Velg stigning etter form og mål for økten."),
            .init(slug: "treadmill-walking", name: "Treadmill Walking", norwegianName: "Gå på tredemølle",
                  primary: "Full Body", secondary: [], equipment: ["Treadmill"],
                  englishInstruction: "Walk at a comfortable pace with an upright posture. Adjust speed and incline as desired.",
                  norwegianInstruction: "Gå i ønsket tempo med oppreist holdning. Tilpass fart og stigning etter behov."),
            .init(slug: "incline-treadmill-running", name: "Incline Treadmill Running", norwegianName: "Løping på tredemølle med stigning",
                  primary: "Full Body", secondary: [], equipment: ["Treadmill"],
                  englishInstruction: "Run at a controlled pace on an inclined treadmill. Adjust speed and incline to your fitness and workout goal.",
                  norwegianInstruction: "Løp i kontrollert tempo på tredemølle med stigning. Tilpass fart og stigning til form og mål."),
            .init(slug: "pogo-jumps", name: "Pogo Jumps", norwegianName: "Ankelhopp",
                  primary: "Calves", secondary: ["Quads"], equipment: ["Bodyweight"],
                  englishInstruction: "Stand tall with soft knees; make small repeated ankle-driven jumps. Land quietly and keep contact brief.", norwegianInstruction: "Stå oppreist med myke knær. Gjør små gjentatte hopp fra anklene. Land mykt og hold bakkekontakten kort."),
            .init(slug: "drop-jump", name: "Drop Jump", norwegianName: "Fallhopp",
                  primary: "Calves", secondary: ["Quads","Glutes"], equipment: ["Box"],
                  englishInstruction: "Step off a low stable box without jumping up. On landing rebound vertically, keeping alignment. Reset between repetitions.", norwegianInstruction: "Gå ned fra en lav stabil kasse uten å hoppe opp. Hopp rett opp ved landing med god kne- og fotkontroll. Nullstill mellom hoppene."),
            .init(slug: "standing-broad-jump", name: "Standing Broad Jump", norwegianName: "Stående lengdehopp",
                  primary: "Glutes", secondary: ["Quads","Calves"], equipment: ["Bodyweight"],
                  englishInstruction: "Swing the arms and drive forward from both feet. Land on both feet with hips and knees bent; regain balance.", norwegianInstruction: "Sving armene og hopp fremover fra begge føtter. Land på begge med bøyde hofter og knær. Finn balansen før neste hopp."),
            .init(slug: "skater-jumps", name: "Skater Jumps", norwegianName: "Sideveis skøytehopp",
                  primary: "Glutes", secondary: ["Quads","Calves"], equipment: ["Bodyweight"],
                  englishInstruction: "Bound sideways from one foot to the other. Control the landing and keep the knee aligned over the foot.", norwegianInstruction: "Hopp sidelengs fra én fot til den andre. Kontroller landingen og hold kneet over foten."),
            .init(slug: "single-leg-hops", name: "Single-Leg Hops", norwegianName: "Ettbeinshopp",
                  primary: "Calves", secondary: ["Quads","Glutes"], equipment: ["Bodyweight"],
                  englishInstruction: "Hop a short distance on one foot and land softly on that foot. Maintain alignment and switch sides.", norwegianInstruction: "Hopp kort på ett bein og land mykt på samme fot. Behold kontrollen og bytt side."),
            .init(slug: "hurdle-hops", name: "Hurdle Hops", norwegianName: "Hekkehopp",
                  primary: "Quads", secondary: ["Calves","Glutes"], equipment: ["Hurdle"],
                  englishInstruction: "Set low stable training hurdles apart. Jump over each with two feet, landing with control before progressing.", norwegianInstruction: "Plasser lave treningshekker med god avstand. Hopp over hver med begge føtter og kontroller landingen før neste hopp."),
            .init(slug: "bounding", name: "Bounding", norwegianName: "Eksplosive løpesteg",
                  primary: "Glutes", secondary: ["Quads","Calves"], equipment: ["Bodyweight"],
                  englishInstruction: "Drive one knee forward and push off the opposite foot. Alternate exaggerated springy strides with controlled landings.", norwegianInstruction: "Driv ett kne frem og skyv fra med motsatt fot. Veksle mellom lange spenstige steg med kontrollerte landinger."),
            .init(slug: "medicine-ball-chest-pass", name: "Medicine Ball Chest Pass", norwegianName: "Brystkast med medisinball",
                  primary: "Chest", secondary: ["Triceps","Shoulders"], equipment: ["Medicine Ball"],
                  englishInstruction: "Hold a light medicine ball at chest level. Push it explosively toward a suitable wall or partner; reset safely.", norwegianInstruction: "Hold en lett medisinball foran brystet. Kast eksplosivt mot en egnet vegg eller partner. Nullstill trygt."),
            .init(slug: "belt-squat", name: "Belt Squat", norwegianName: "Belteknebøy",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Belt Squat Machine"],
                  englishInstruction: "Secure the belt around the hips and stand over the platform. Squat with stable feet, then stand without pulling on the handles.", norwegianInstruction: "Fest beltet rundt hoftene og stå stødig på plattformen. Senk deg i knebøy og reis deg uten å dra i håndtakene."),
            .init(slug: "pendulum-squat", name: "Pendulum Squat", norwegianName: "Pendulum-knebøy",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Pendulum Squat Machine"],
                  englishInstruction: "Adjust the machine and brace against its pads. Lower with controlled knees and press through the whole foot.", norwegianInstruction: "Still inn apparatet og støtt kroppen mot putene. Senk deg med kontrollerte knær og press gjennom hele foten."),
            .init(slug: "safety-bar-squat", name: "Safety Bar Squat", norwegianName: "Knebøy med sikkerhetsstang",
                  primary: "Quads", secondary: ["Glutes","Core"], equipment: ["Safety Squat Bar","Rack"],
                  englishInstruction: "Set the padded bar securely on the shoulders. Brace and squat with stable feet, then stand tall.", norwegianInstruction: "Plasser den polstrede stangen sikkert på skuldrene. Spenn kjernen, gjør knebøy med stabile føtter og reis deg."),
            .init(slug: "bayesian-curl", name: "Bayesian Cable Curl", norwegianName: "Bicepscurl med kabel bak kroppen",
                  primary: "Biceps", secondary: ["Forearms"], equipment: ["Cable"],
                  englishInstruction: "Face away from a low pulley with the arm slightly behind the torso. Curl without swinging the shoulder and lower slowly.", norwegianInstruction: "Stå med ryggen mot et lavt kabeldrag og armen litt bak kroppen. Bøy albuen uten å svinge skulderen og senk kontrollert."),
            .init(slug: "glute-ham-raise", name: "Glute-Ham Raise", norwegianName: "Sete- og hamstringhev",
                  primary: "Hamstrings", secondary: ["Glutes","Calves"], equipment: ["Glute Ham Developer"],
                  englishInstruction: "Secure the feet in the glute-ham developer. Lower the torso with hips extended, then bend the knees to return under control.", norwegianInstruction: "Fest føttene i GHD-apparatet. Senk overkroppen med strake hofter og bøy knærne for å komme kontrollert tilbake."),
            .init(slug: "reverse-hyperextension", name: "Reverse Hyperextension", norwegianName: "Omvendt rygghev",
                  primary: "Glutes", secondary: ["Hamstrings","Lower Back"], equipment: ["Reverse Hyper Machine"],
                  englishInstruction: "Support the torso on the pad and let the legs hang. Raise the legs with hip extension without swinging or arching the lower back.", norwegianInstruction: "Støtt overkroppen på puten og la beina henge. Løft beina ved å strekke hoftene uten å svinge eller svaie i korsryggen."),
            .init(slug: "seal-row", name: "Seal Row", norwegianName: "Bryststøttet stangroing på flat benk",
                  primary: "Back", secondary: ["Biceps"], equipment: ["Barbell","Bench"],
                  englishInstruction: "Lie face down on a securely elevated flat bench. Row the bar toward the lower chest without lifting the torso.", norwegianInstruction: "Ligg på magen på en sikkert hevet flat benk. Ro stangen mot nedre bryst uten å løfte overkroppen."),
            .init(slug: "meadows-row", name: "Meadows Row", norwegianName: "Enarms landmine-roing",
                  primary: "Back", secondary: ["Biceps","Forearms"], equipment: ["Landmine","Barbell"],
                  englishInstruction: "Stand side-on to the secured bar end, hinge and support the free arm. Row the sleeve toward the torso without twisting.", norwegianInstruction: "Stå sidelengs ved den festede stangen, bøy i hofta og støtt den frie armen. Ro stangenden mot kroppen uten å vri ryggen."),
            .init(slug: "b-stance-barbell-deadlift", name: "B-Stance Barbell Deadlift", norwegianName: "Markløft med forskjøvet fotstilling og stang",
                  primary: "Hamstrings", secondary: ["Glutes","Back"], equipment: ["Barbell"],
                  englishInstruction: "Set one foot slightly behind as a kickstand. Hinge with most weight on the front foot; keep the bar close and switch sides.", norwegianInstruction: "Sett én fot litt bak som støtte. Bøy i hofta med mest vekt på fremre fot, hold stangen nær kroppen og bytt side."),
            .init(slug: "backward-sled-drag", name: "Backward Sled Drag", norwegianName: "Baklengs sledetrekk",
                  primary: "Quads", secondary: ["Calves","Glutes"], equipment: ["Sled","Strap"],
                  englishInstruction: "Attach a suitable strap to the sled. Walk backward with short controlled steps along a clear path, keeping the torso steady.", norwegianInstruction: "Fest en egnet stropp i sleden. Gå baklengs med korte kontrollerte steg langs en fri bane og hold overkroppen stabil."),
            .init(slug: "bent-knee-calf-raise", name: "Standing Bent-Knee Calf Raise", norwegianName: "Stående tåhev med bøyd kne",
                  primary: "Calves", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Stand with knees bent and hold a support if needed. Raise and lower the heels while maintaining the knee angle.", norwegianInstruction: "Stå med bøyde knær og hold i en støtte ved behov. Løft og senk hælene mens knevinkelen holdes stabil."),
            .init(slug: "wall-tibialis-raise", name: "Wall Tibialis Raise", norwegianName: "Tåtrekk mot vegg",
                  primary: "Calves", secondary: [], equipment: ["Bodyweight","Wall"],
                  englishInstruction: "Lean your back against a wall with feet slightly forward. Keep heels down and lift the toes toward the shins; lower slowly.", norwegianInstruction: "Len ryggen mot veggen med føttene litt frem. Hold hælene i gulvet og løft tærne mot leggene. Senk rolig."),
            .init(slug: "step-down", name: "Step-Down", norwegianName: "Kontrollert nedsteg fra kasse",
                  primary: "Quads", secondary: ["Glutes","Calves"], equipment: ["Box"],
                  englishInstruction: "Stand on a low step on one leg. Slowly lower the other heel toward the floor, then return without pushing off the floor.", norwegianInstruction: "Stå på ett bein på en lav kasse. Senk den andre hælen langsomt mot gulvet og reis deg uten fraspark fra gulvet."),
            .init(slug: "a-skip", name: "A-Skip", norwegianName: "A-skip",
                  primary: "Hip Flexors", secondary: ["Calves","Glutes"], equipment: ["Bodyweight"],
                  englishInstruction: "Skip forward with an upright torso, lifting one knee at a time and landing under the hips. Coordinate opposite arms.", norwegianInstruction: "Hopp lett fremover med oppreist kropp, løft ett kne av gangen og land under hoftene. Bruk motsatt arm."),
            .init(slug: "b-skip", name: "B-Skip", norwegianName: "B-skip",
                  primary: "Hip Flexors", secondary: ["Hamstrings","Calves"], equipment: ["Bodyweight"],
                  englishInstruction: "Lift the knee as in an A-skip, extend the lower leg gently and sweep the foot down under the hip. Alternate legs.", norwegianInstruction: "Løft kneet som i A-skip, strekk leggen lett frem og før foten ned under hofta. Veksle bein."),
            .init(slug: "ankling", name: "Ankling", norwegianName: "Ankeltripping",
                  primary: "Calves", secondary: ["Hip Flexors"], equipment: ["Bodyweight"],
                  englishInstruction: "Take small quick steps forward with low knee lift. Move lightly through the ankles and keep contacts under the body.", norwegianInstruction: "Ta små raske steg fremover med lavt kneløft. Jobb lett gjennom anklene og land under kroppen."),
            .init(slug: "wall-knee-drive", name: "Wall Knee Drive", norwegianName: "Knedriv mot vegg",
                  primary: "Hip Flexors", secondary: ["Core","Calves"], equipment: ["Wall"],
                  englishInstruction: "Lean into a wall with straight body alignment. Drive one knee up without rounding the back, then alternate.", norwegianInstruction: "Len deg mot veggen med kroppen i en rett linje. Driv ett kne opp uten å krumme ryggen, og veksle."),
            .init(slug: "straight-leg-bounds", name: "Straight-Leg Bounds", norwegianName: "Løpsdrill med strake bein",
                  primary: "Hamstrings", secondary: ["Glutes","Calves"], equipment: ["Bodyweight"],
                  englishInstruction: "Move forward with springy strides and relatively straight, not locked, knees. Land beneath the hips without reaching too far.", norwegianInstruction: "Beveg deg fremover med spenstige steg og relativt strake, ikke låste knær. Land under hoftene uten å strekke foten for langt frem."),
            .init(slug: "spanish-squat", name: "Spanish Squat", norwegianName: "Spansk knebøy",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Resistance Band","Rack"],
                  englishInstruction: "Secure a wide strong strap or band behind the knees to a stable anchor. Sit back with an upright torso and return with control.", norwegianInstruction: "Fest en bred solid stropp eller strikk bak knærne til et stabilt feste. Sett deg bakover med oppreist overkropp og reis deg kontrollert."),
            .init(slug: "assisted-nordic-curl", name: "Assisted Nordic Curl", norwegianName: "Assistert Nordic hamstring",
                  primary: "Hamstrings", secondary: ["Glutes","Core"], equipment: ["Resistance Band"],
                  englishInstruction: "Secure the ankles and use a safely anchored band to assist the torso. Lower slowly from the knees, then use assistance to return.", norwegianInstruction: "Fest anklene og bruk en sikkert festet strikk til å avlaste overkroppen. Senk deg rolig fra knærne og bruk hjelp på vei opp."),
            .init(slug: "short-foot-exercise", name: "Short Foot Exercise", norwegianName: "Kortfotøvelse",
                  primary: "Feet", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Keep heel and toes in contact with the floor. Draw the ball of the foot gently toward the heel without curling the toes, then release.", norwegianInstruction: "Hold hæl og tær mot gulvet. Trekk tåballen forsiktig mot hælen uten å krølle tærne, og slipp opp."),
            .init(slug: "toe-yoga", name: "Toe Yoga", norwegianName: "Tåkontroll",
                  primary: "Feet", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Keep the foot flat. Lift the big toe while the others stay down, then reverse the pattern without rolling the ankle.", norwegianInstruction: "Hold foten flat. Løft stortåen mens de andre tærne ligger nede, og bytt mønster uten å rulle ankelen."),
            .init(slug: "push-up-plus", name: "Push-Up Plus", norwegianName: "Skulderbladarmheving",
                  primary: "Shoulders", secondary: ["Chest","Core"], equipment: ["Bodyweight"],
                  englishInstruction: "In a high plank keep the elbows straight. Let shoulder blades move together slightly, then push the floor away to spread them.", norwegianInstruction: "Stå i høy planke med strake albuer. La skulderbladene nærme seg litt og press deretter gulvet fra deg slik at de glir fra hverandre."),
            .init(slug: "wall-slide", name: "Wall Slide", norwegianName: "Armglidning mot vegg",
                  primary: "Shoulders", secondary: ["Upper Back"], equipment: ["Wall"],
                  englishInstruction: "Place forearms against a wall. Slide them upward within a comfortable range without shrugging or arching the back, then lower.", norwegianInstruction: "Plasser underarmene mot veggen. Før dem oppover i et behagelig utslag uten skuldertrekk eller svai i ryggen, og senk igjen."),
            .init(slug: "side-lying-external-rotation", name: "Side-Lying Shoulder External Rotation", norwegianName: "Sideliggende utoverrotasjon i skulder",
                  primary: "Shoulders", secondary: [], equipment: ["Dumbbells"],
                  englishInstruction: "Lie on your side with upper elbow bent and tucked against the ribs. Rotate a light dumbbell upward without rolling the torso, then lower.", norwegianInstruction: "Ligg på siden med øverste albue bøyd inntil ribbeina. Roter en lett manual opp uten å rulle overkroppen, og senk rolig."),
            .init(slug: "star-excursion-balance", name: "Star Excursion Balance", norwegianName: "Ettbeinsbalanse med rekkeøvelse",
                  primary: "Glutes", secondary: ["Quads","Calves"], equipment: ["Bodyweight"],
                  englishInstruction: "Stand on one leg and reach the other foot in several directions. Tap lightly and return to center without losing balance.", norwegianInstruction: "Stå på ett bein og før den andre foten i flere retninger. Berør gulvet lett og gå tilbake til midten uten å miste balansen."),
            .init(slug: "single-leg-balance", name: "Single-Leg Balance", norwegianName: "Ettbeinsstående uten støtte",
                  primary: "Glutes", secondary: ["Calves","Core"], equipment: ["Bodyweight"],
                  englishInstruction: "Stand on one foot on a firm floor, with a support within reach. Hold the pelvis level and maintain balance; change sides.", norwegianInstruction: "Stå på én fot på fast gulv med støtte innen rekkevidde. Hold hofta vannrett og behold balansen. Bytt side."),
            .init(slug: "sit-to-stand", name: "Sit-to-Stand", norwegianName: "Reise seg fra stol",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Chair"],
                  englishInstruction: "Sit on a stable chair with feet planted. Lean slightly forward, stand without momentum, then sit down slowly.", norwegianInstruction: "Sitt på en stabil stol med føttene i gulvet. Len deg litt frem, reis deg uten fart og sett deg langsomt ned."),
            .init(slug: "lateral-step-up", name: "Lateral Step-Up", norwegianName: "Sideveis oppsteg på kasse",
                  primary: "Glutes", secondary: ["Quads","Calves"], equipment: ["Box"],
                  englishInstruction: "Stand sideways next to a low stable box. Step up with the nearer foot and lower slowly, then switch sides.", norwegianInstruction: "Stå sidelengs ved en lav stabil kasse. Gå opp med nærmeste fot, senk deg rolig og bytt side."),
            .init(slug: "eccentric-heel-drop", name: "Eccentric Heel Drop", norwegianName: "Eksentrisk hælsenking",
                  primary: "Calves", secondary: [], equipment: ["Step"],
                  englishInstruction: "Rise onto both toes with a rail for support. Transfer weight to one leg and lower the heel slowly within a comfortable range; use both legs to rise.", norwegianInstruction: "Hev deg på begge tær med støtte. Flytt vekten til ett bein og senk hælen langsomt i et behagelig utslag. Bruk begge bein på vei opp."),
            .init(slug: "v-ups", name: "V-ups", norwegianName: "V-ups", primary: "Core", secondary: ["Hip Flexors"], equipment: ["Bodyweight"], englishInstruction: "Train abdominal strength by raising the torso and legs together into a V shape.", norwegianInstruction: "Tren magestyrke ved å løfte overkroppen og beina samtidig til en V-form."),
            .init(slug: "weighted-v-ups", name: "Weighted V-ups", norwegianName: "V-ups med vekt", primary: "Core", secondary: ["Hip Flexors"], equipment: ["Weight Plate"], englishInstruction: "Train loaded abdominal compression through simultaneous trunk and leg elevation.", norwegianInstruction: "Tren magen med ekstra belastning ved samtidig løft av overkropp og bein."),
            .init(slug: "90-degree-crunch", name: "90-Degree Crunch", norwegianName: "Crunch med 90 graders knevinkel", primary: "Core", secondary: [], equipment: ["Bodyweight"], englishInstruction: "Train abdominal flexion while holding the hips and knees at 90 degrees.", norwegianInstruction: "Tren magefleksjon mens hofter og knær holdes i 90 graders vinkel."),
            .init(slug: "hanging-oblique-knee-raise", name: "Hanging Oblique Knee Raise", norwegianName: "Hengende skrå kneløft", primary: "Core", secondary: ["Forearms","Hip Flexors"], equipment: ["Pull-up Bar"], englishInstruction: "Train the obliques with a controlled diagonal pelvic curl.", norwegianInstruction: "Tren skrå magemuskler med kontrollert diagonal bekkenrull."),
            .init(slug: "trx-pike", name: "TRX Pike", norwegianName: "Pike i treningsslynge", primary: "Core", secondary: ["Shoulders","Hip Flexors"], equipment: ["Suspension Trainer"], englishInstruction: "Train abdominal compression and shoulder stability in suspension.", norwegianInstruction: "Tren magekompresjon og skulderstabilitet i slynge."),
            .init(slug: "trx-bosu-pike", name: "TRX BOSU Pike", norwegianName: "Pike i treningsslynge på BOSU", primary: "Core", secondary: ["Shoulders","Hip Flexors"], equipment: ["Suspension Trainer","BOSU"], englishInstruction: "Combine suspended hip flexion with an unstable hand support.", norwegianInstruction: "Kombiner hoftefleksjon i slynge med ustabil håndstøtte."),
            .init(slug: "strict-toes-to-bar", name: "Strict Toes-to-Bar", norwegianName: "Hengende beinløft helt til stang", primary: "Core", secondary: ["Hip Flexors","Forearms","Lats"], equipment: ["Pull-up Bar"], englishInstruction: "Train full-range hanging abdominal compression without kipping.", norwegianInstruction: "Tren hengende magekompresjon i fullt bevegelsesutslag uten kipping."),
            .init(slug: "up-down-carry", name: "Up/Down Carry", norwegianName: "Asymmetrisk bæring", primary: "Core", secondary: ["Shoulders","Forearms"], equipment: ["Kettlebell"], englishInstruction: "Challenge trunk stability with unequal arm positions.", norwegianInstruction: "Utfordre kjernestabiliteten med ulike armposisjoner."),
            .init(slug: "reverse-crunch-with-lift", name: "Reverse Crunch with Lift", norwegianName: "Omvendt crunch med bekkenløft", primary: "Core", secondary: [], equipment: ["Bodyweight"], englishInstruction: "Emphasize controlled posterior pelvic tilt.", norwegianInstruction: "Tren kontrollert bakovertilt av bekkenet."),
            .init(slug: "short-side-plank", name: "Short Side Plank", norwegianName: "Sideplanke på knær", primary: "Core", secondary: ["Shoulders","Glutes"], equipment: ["Bodyweight"], englishInstruction: "Build lateral trunk stability with a shorter lever.", norwegianInstruction: "Bygg sidestabilitet med kortere vektarm."),
            .init(slug: "copenhagen-plank-leg-raise", name: "Copenhagen Plank with Leg Raise", norwegianName: "Københavnerplanke med beinløft", primary: "Core", secondary: ["Adductors","Shoulders"], equipment: ["Bench"], englishInstruction: "Train hip adduction and lateral trunk stability.", norwegianInstruction: "Tren innside lår og sidestabilitet i kjernen."),
            .init(slug: "ab-mat-reverse-crunch", name: "Ab Mat Reverse Crunch", norwegianName: "Omvendt crunch med magematte", primary: "Core", secondary: [], equipment: ["Ab Mat"], englishInstruction: "Practice controlled pelvic curling with lumbar support.", norwegianInstruction: "Tren kontrollert bekkenrull med støtte under korsryggen."),
            .init(slug: "garhammer-raise", name: "Garhammer Raise", norwegianName: "Garhammer-løft", primary: "Core", secondary: [], equipment: ["Pull-up Bar"], englishInstruction: "Train abdominal pelvic curl with bent knees.", norwegianInstruction: "Tren magen med bekkenrull og bøyde knær."),
            .init(slug: "face-away-cable-crunch", name: "Face-away Cable Crunch", norwegianName: "Kabelcrunch med ryggen mot apparatet", primary: "Core", secondary: [], equipment: ["Cable"], englishInstruction: "Load abdominal flexion against a cable from behind.", norwegianInstruction: "Belast magefleksjon med kabeltrekk bakfra."),
            .init(slug: "ab-mat-crunch", name: "Ab Mat Crunch", norwegianName: "Crunch med magematte", primary: "Core", secondary: [], equipment: ["Ab Mat"], englishInstruction: "Train abdominal flexion through a comfortable range.", norwegianInstruction: "Tren magefleksjon gjennom et komfortabelt bevegelsesutslag."),
            .init(slug: "plank-pull-through", name: "Plank Pull-through", norwegianName: "Planke med gjennomtrekk", primary: "Core", secondary: [], equipment: ["Dumbbells"], englishInstruction: "Resist trunk rotation while moving a weight across the floor.", norwegianInstruction: "Motstå rotasjon mens en vekt flyttes langs gulvet."),
            .init(slug: "weighted-decline-crunch", name: "Weighted Decline Crunch", norwegianName: "Crunch med vekt på skråbenk", primary: "Core", secondary: [], equipment: ["Bench","Weight Plate"], englishInstruction: "Progressively load abdominal flexion on a decline bench.", norwegianInstruction: "Øk belastningen gradvis ved magefleksjon på skråbenk."),
            .init(slug: "weighted-plank", name: "Weighted Plank", norwegianName: "Planke med vekt",
                  primary: "Core", secondary: ["Shoulders", "Glutes"], equipment: ["Weight Plate"],
                  englishInstruction: "A forearm plank with extra resistance from a weight plate that challenges core strength and stability.",
                  norwegianInstruction: "En planke med ekstra belastning fra en vektskive som utfordrer kjernestyrke og stabilitet."),
            .init(slug: "iron-grip", name: "Jerngrep", norwegianName: "Jerngrep",
                  primary: "Forearms", secondary: ["Core"], equipment: ["Dumbbells"],
                  englishInstruction: "Hold a heavy dumbbell or farmer's handle in each hand with straight arms. Keep the shoulders down and the trunk braced. The result is how long the grip holds.",
                  norwegianInstruction: "Hold en tung manual eller et farmerhåndtak i hver hånd med strake armer. Hold skuldrene nede og kjernen spent. Resultatet er hvor lenge grepet holder."),
            .init(slug: "bench-press", name: "Bench Press", norwegianName: "Benkpress",
                  primary: "Chest", secondary: ["Triceps", "Shoulders"], equipment: ["Barbell", "Bench"],
                  englishInstruction: "Lower the bar under control to your chest and press up with steady feet.",
                  norwegianInstruction: "Senk stangen kontrollert mot brystet og press opp med føttene stabilt i gulvet."),
            .init(slug: "incline-bench-press", name: "Incline Bench Press", norwegianName: "Skråbenk med stang",
                  primary: "Chest", secondary: ["Shoulders", "Triceps"], equipment: ["Barbell", "Bench"],
                  englishInstruction: "Set the bench on an incline, lower the bar toward the upper chest and press up.",
                  norwegianInstruction: "Still benken på skrå, senk stangen mot øvre del av brystet og press opp."),
            .init(slug: "incline-dumbbell-bench-press", name: "Incline Dumbbell Bench Press", norwegianName: "Skråbenk med manualer",
                  primary: "Chest", secondary: ["Shoulders", "Triceps"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Set the bench to about 20–35 degrees. Lower the dumbbells beside the upper chest and press upward with control.",
                  norwegianInstruction: "Still benken på omtrent 20–35 grader. Senk manualene mot øvre del av brystet og press kontrollert opp."),
            .init(slug: "flat-dumbbell-chest-fly", name: "Flat Dumbbell Chest Fly", norwegianName: "Flyes på flat benk med manualer",
                  primary: "Chest", secondary: ["Shoulders"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Keep a slight elbow bend, lower both arms into a comfortable stretch and bring the weights together above the chest.",
                  norwegianInstruction: "Hold lett bøy i albuene, senk armene kontrollert ut til siden og før manualene sammen over brystet."),
            .init(slug: "dumbbell-bench-press", name: "Dumbbell Bench Press", norwegianName: "Benkpress med manualer",
                  primary: "Chest", secondary: ["Triceps", "Shoulders"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Lower both dumbbells beside the chest and press vertically without bouncing.",
                  norwegianInstruction: "Senk manualene ved siden av brystet og press kontrollert opp uten å sprette."),
            .init(slug: "dumbbell-fly", name: "Dumbbell Fly", norwegianName: "Flyes med manualer",
                  primary: "Chest", secondary: ["Shoulders"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Open the arms with slightly bent elbows and bring them back above the chest.",
                  norwegianInstruction: "Åpne armene med lett bøy i albuene, og før manualene sammen over brystet."),
            .init(slug: "push-up", name: "Push-Up", norwegianName: "Armheving",
                  primary: "Chest", secondary: ["Triceps", "Core"], equipment: ["Bodyweight"],
                  englishInstruction: "Keep a straight body, lower your chest between the hands and push back up.",
                  norwegianInstruction: "Hold kroppen strak, senk brystet mellom hendene og press deg opp igjen."),
            .init(slug: "chest-press-machine", name: "Chest Press Machine", norwegianName: "Brystpress i apparat",
                  primary: "Chest", secondary: ["Triceps", "Shoulders"], equipment: ["Machine"],
                  englishInstruction: "Adjust the seat and press the handles forward while keeping shoulders stable.",
                  norwegianInstruction: "Juster setet og press håndtakene frem med skuldrene stabilt mot ryggstøtten."),
            .init(slug: "cable-fly", name: "Cable Fly", norwegianName: "Kabel-flyes",
                  primary: "Chest", secondary: ["Shoulders"], equipment: ["Cable"],
                  englishInstruction: "Bring the handles together in front of the chest with steady elbows.",
                  norwegianInstruction: "Før håndtakene sammen foran brystet med rolig tempo og stabile albuer."),
            .init(slug: "pull-up", name: "Pull-Up", norwegianName: "Kroppsheving",
                  primary: "Back", secondary: ["Biceps", "Core"], equipment: ["Pull-up Bar"],
                  englishInstruction: "Pull your chest toward the bar without swinging and lower with control.",
                  norwegianInstruction: "Trekk brystet opp mot stangen uten å svinge, og senk deg kontrollert."),
            .init(slug: "lat-pulldown", name: "Lat Pulldown", norwegianName: "Nedtrekk",
                  primary: "Back", secondary: ["Biceps"], equipment: ["Cable"],
                  englishInstruction: "Pull the bar toward the upper chest while keeping the torso mostly upright.",
                  norwegianInstruction: "Trekk stangen mot øvre bryst mens du holder overkroppen mest mulig oppreist."),
            .init(slug: "seated-cable-row", name: "Seated Cable Row", norwegianName: "Sittende kabelroing",
                  primary: "Back", secondary: ["Biceps"], equipment: ["Cable"],
                  englishInstruction: "Row toward the lower ribs while keeping the back neutral and shoulders low.",
                  norwegianInstruction: "Trekk håndtaket mot nedre ribbein med nøytral rygg og lave skuldre."),
            .init(slug: "barbell-row", name: "Barbell Bent-Over Row", norwegianName: "Foroverbøyd stangroing",
                  primary: "Back", secondary: ["Biceps", "Core"], equipment: ["Barbell"],
                  englishInstruction: "Hinge at the hips, brace the trunk and pull the bar toward the abdomen.",
                  norwegianInstruction: "Bøy i hoften, stram kjernen og trekk stangen inn mot magen."),
            .init(slug: "one-arm-dumbbell-row", name: "One-Arm Dumbbell Row", norwegianName: "Enarms roing med manual",
                  primary: "Back", secondary: ["Biceps"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Support your body, pull the dumbbell toward the hip and lower slowly.",
                  norwegianInstruction: "Støtt kroppen, trekk manualen mot hoften og senk rolig."),
            .init(slug: "chest-supported-row", name: "Chest-Supported Row", norwegianName: "Bryststøttet roing",
                  primary: "Back", secondary: ["Biceps"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Keep your chest on the bench and row the weights without lifting the torso.",
                  norwegianInstruction: "Hold brystet mot benken og ro manualene uten å løfte overkroppen."),
            .init(slug: "back-extension", name: "Back Extension", norwegianName: "Rygghev",
                  primary: "Back", secondary: ["Glutes", "Hamstrings"], equipment: ["Back Extension Bench"],
                  englishInstruction: "Hinge at the hips and raise the torso until the body is straight.",
                  norwegianInstruction: "Bøy i hoften og løft overkroppen til kroppen danner en rett linje."),
            .init(slug: "overhead-press", name: "Barbell Overhead Press", norwegianName: "Skulderpress med stang",
                  primary: "Shoulders", secondary: ["Triceps", "Core"], equipment: ["Barbell"],
                  englishInstruction: "Press the bar straight overhead while keeping your ribs down.",
                  norwegianInstruction: "Press stangen rett over hodet mens du holder ribbeina nede."),
            .init(slug: "dumbbell-shoulder-press", name: "Dumbbell Shoulder Press", norwegianName: "Skulderpress med manualer",
                  primary: "Shoulders", secondary: ["Triceps"], equipment: ["Dumbbells"],
                  englishInstruction: "Press the dumbbells overhead with control and avoid arching the back.",
                  norwegianInstruction: "Press manualene kontrollert over hodet uten å svaie i ryggen."),
            .init(slug: "lateral-raise", name: "Dumbbell Lateral Raise", norwegianName: "Sidehev med manualer",
                  primary: "Shoulders", secondary: [], equipment: ["Dumbbells"],
                  englishInstruction: "Raise the arms to about shoulder height with a soft bend in the elbows.",
                  norwegianInstruction: "Løft armene til omtrent skulderhøyde med lett bøy i albuene."),
            .init(slug: "rear-delt-fly", name: "Rear Delt Fly", norwegianName: "Omvendt flyes",
                  primary: "Shoulders", secondary: ["Back"], equipment: ["Dumbbells"],
                  englishInstruction: "Hinge forward and open the arms sideways without shrugging.",
                  norwegianInstruction: "Len deg frem og før armene ut til siden uten å trekke skuldrene opp."),
            .init(slug: "face-pull", name: "Face Pull", norwegianName: "Face pull",
                  primary: "Shoulders", secondary: ["Back"], equipment: ["Cable"],
                  englishInstruction: "Pull the rope toward face height with elbows high and shoulders relaxed.",
                  norwegianInstruction: "Trekk tauet mot ansiktshøyde med høye albuer og avslappede skuldre."),
            .init(slug: "dumbbell-curl", name: "Dumbbell Biceps Curl", norwegianName: "Bicepscurl med manualer",
                  primary: "Biceps", secondary: ["Forearms"], equipment: ["Dumbbells"],
                  englishInstruction: "Curl the weights without swinging the torso, then lower slowly.",
                  norwegianInstruction: "Bøy albuene uten å svinge overkroppen, og senk manualene rolig."),
            .init(slug: "hammer-curl", name: "Hammer Curl", norwegianName: "Hammercurl",
                  primary: "Biceps", secondary: ["Forearms"], equipment: ["Dumbbells"],
                  englishInstruction: "Keep palms facing inward while curling and lowering the dumbbells.",
                  norwegianInstruction: "Hold håndflatene vendt innover mens du løfter og senker manualene."),
            .init(slug: "barbell-curl", name: "Barbell Curl", norwegianName: "Bicepscurl med stang",
                  primary: "Biceps", secondary: ["Forearms"], equipment: ["Barbell"],
                  englishInstruction: "Curl the bar with elbows near your sides and control the descent.",
                  norwegianInstruction: "Løft stangen med albuene nær kroppen og senk kontrollert."),
            .init(slug: "triceps-pushdown", name: "Triceps Pushdown", norwegianName: "Triceps nedpress",
                  primary: "Triceps", secondary: [], equipment: ["Cable"],
                  englishInstruction: "Keep elbows beside the torso and extend the arms downward.",
                  norwegianInstruction: "Hold albuene inntil kroppen og strekk armene nedover."),
            .init(slug: "overhead-triceps-extension", name: "Overhead Triceps Extension", norwegianName: "Triceps over hodet",
                  primary: "Triceps", secondary: [], equipment: ["Dumbbells"],
                  englishInstruction: "Lower the weight behind the head by bending the elbows, then extend.",
                  norwegianInstruction: "Senk vekten bak hodet ved å bøye albuene, og strekk armene opp."),
            // Isolated squat prototype: a distinct catalog ID for testing exercise
            // presentation. Keep the existing squat variants and their IDs intact.
            .init(slug: "test-bodyweight-squat", name: "test", norwegianName: "test",
                  primary: "Quads", secondary: ["Glutes", "Core"], equipment: ["Bodyweight"],
                  englishInstruction: "Stand with feet roughly shoulder-width apart, brace your trunk, bend your knees and hips to squat with control, then press through your feet to stand.",
                  norwegianInstruction: "Stå med føttene omtrent i skulderbreddes avstand. Stram magen, bøy i hofter og knær og senk deg kontrollert ned. Press gjennom føttene og reis deg opp igjen."),
            .init(slug: "back-squat", name: "Barbell Back Squat", norwegianName: "Knebøy med stang",
                  primary: "Quads", secondary: ["Glutes", "Core"], equipment: ["Barbell", "Rack"],
                  englishInstruction: "Squat between your hips and knees with steady feet, then stand tall.",
                  norwegianInstruction: "Sett deg ned i knebøy med stabile føtter og reis deg kontrollert opp."),
            .init(slug: "front-squat", name: "Front Squat", norwegianName: "Frontbøy",
                  primary: "Quads", secondary: ["Glutes", "Core"], equipment: ["Barbell", "Rack"],
                  englishInstruction: "Keep the bar in front of the shoulders and chest high throughout the squat.",
                  norwegianInstruction: "Hold stangen foran skuldrene og brystet høyt gjennom knebøyen."),
            .init(slug: "goblet-squat", name: "Goblet Squat", norwegianName: "Goblet squat",
                  primary: "Quads", secondary: ["Glutes", "Core"], equipment: ["Dumbbells"],
                  englishInstruction: "Hold a weight at the chest and squat down between the knees.",
                  norwegianInstruction: "Hold en vekt foran brystet og sett deg ned mellom knærne."),
            .init(slug: "leg-press", name: "Leg Press", norwegianName: "Beinpress",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Machine"],
                  englishInstruction: "Press the platform through the feet without locking the knees.",
                  norwegianInstruction: "Press platen fra deg gjennom føttene uten å låse knærne."),
            .init(slug: "leg-extension", name: "Leg Extension", norwegianName: "Beinstrekk",
                  primary: "Quads", secondary: [], equipment: ["Machine"],
                  englishInstruction: "Extend the knees against the pad and lower the weight slowly.",
                  norwegianInstruction: "Strekk knærne mot puten og senk vekten kontrollert."),
            .init(slug: "bulgarian-split-squat", name: "Bulgarian Split Squat", norwegianName: "Bulgarsk utfall",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Bench", "Dumbbells"],
                  englishInstruction: "Keep the rear foot supported and lower the front knee with control.",
                  norwegianInstruction: "Ha bakre fot på benken og senk kroppen kontrollert over fremre bein."),
            .init(slug: "walking-lunge", name: "Walking Lunge", norwegianName: "Gående utfall",
                  primary: "Quads", secondary: ["Glutes", "Hamstrings"], equipment: ["Bodyweight", "Dumbbells"],
                  englishInstruction: "Step forward into a lunge and push through the front foot to continue.",
                  norwegianInstruction: "Ta et steg frem i utfall og press gjennom fremre fot til neste steg."),
            .init(slug: "romanian-deadlift", name: "Romanian Deadlift", norwegianName: "Rumensk markløft",
                  primary: "Hamstrings", secondary: ["Glutes", "Back"], equipment: ["Barbell"],
                  englishInstruction: "Hinge backward at the hips with soft knees and keep the bar near the legs.",
                  norwegianInstruction: "Skyv hoften bakover med lett bøy i knærne, og hold stangen nær bena."),
            .init(slug: "deadlift", name: "Conventional Deadlift", norwegianName: "Markløft",
                  primary: "Glutes", secondary: ["Hamstrings", "Back", "Core"], equipment: ["Barbell"],
                  englishInstruction: "Brace, push through the floor and lift the bar close to your body.",
                  norwegianInstruction: "Spenn kjernen, press gjennom gulvet og løft stangen tett inntil kroppen."),
            .init(slug: "lying-leg-curl", name: "Lying Leg Curl", norwegianName: "Liggende lårcurl",
                  primary: "Hamstrings", secondary: [], equipment: ["Machine"],
                  englishInstruction: "Curl the ankles toward the glutes without lifting the hips off the pad.",
                  norwegianInstruction: "Bøy knærne mot setet uten å løfte hoftene fra benken."),
            .init(slug: "seated-leg-curl", name: "Seated Leg Curl", norwegianName: "Sittende lårcurl",
                  primary: "Hamstrings", secondary: [], equipment: ["Machine"],
                  englishInstruction: "Pull the lower legs under the seat and return slowly.",
                  norwegianInstruction: "Trekk leggene bakover under setet og før dem rolig tilbake."),
            .init(slug: "hip-thrust", name: "Barbell Hip Thrust", norwegianName: "Hip thrust med stang",
                  primary: "Glutes", secondary: ["Hamstrings"], equipment: ["Barbell", "Bench"],
                  englishInstruction: "Drive the hips upward with shoulders on the bench and pause at the top.",
                  norwegianInstruction: "Press hoften opp med skuldrene mot benken, og stopp kort på toppen."),
            .init(slug: "glute-bridge", name: "Glute Bridge", norwegianName: "Seteløft",
                  primary: "Glutes", secondary: ["Hamstrings", "Core"], equipment: ["Bodyweight"],
                  englishInstruction: "Press through the heels and lift the hips without overextending the back.",
                  norwegianInstruction: "Press gjennom hælene og løft hoften uten å overstrekk ryggen."),
            .init(slug: "standing-calf-raise", name: "Standing Calf Raise", norwegianName: "Stående tåhev",
                  primary: "Calves", secondary: [], equipment: ["Machine"],
                  englishInstruction: "Rise onto the toes and lower the heels under control.",
                  norwegianInstruction: "Hev deg opp på tærne og senk hælene kontrollert."),
            .init(slug: "seated-calf-raise", name: "Seated Calf Raise", norwegianName: "Sittende tåhev",
                  primary: "Calves", secondary: [], equipment: ["Machine"],
                  englishInstruction: "Lift the heels with knees bent and lower steadily.",
                  norwegianInstruction: "Løft hælene med bøyde knær og senk rolig."),
            .init(slug: "six-inch-hold", name: "Six Inch Hold", norwegianName: "Six Inch Hold · Beinhold",
                  primary: "Core", secondary: ["Hip Flexors"], equipment: ["Bodyweight"],
                  englishInstruction: "Lie flat and gently brace the abdomen. Lift straight legs about 15 cm from the floor, keep the lower back stable and hold for time.",
                  norwegianInstruction: "Ligg på ryggen, stram magen og løft strake bein omtrent 15 cm over gulvet. Hold korsryggen stabil og mål tiden."),
            .init(slug: "tabletop-sit-up", name: "90 Degree Tabletop Sit-Up", norwegianName: "Situps med beina i 90 grader",
                  primary: "Core", secondary: ["Hip Flexors"], equipment: ["Bodyweight"],
                  englishInstruction: "Lie on your back with hips and knees at 90 degrees, shins parallel to the floor. Raise the torso in a controlled sit-up while keeping the legs steady.",
                  norwegianInstruction: "Ligg på ryggen med hofter og knær i 90 grader og leggene vannrett. Løft overkroppen kontrollert mens beina holdes stabile."),
            .init(slug: "weighted-russian-twist", name: "Weighted Russian Twist", norwegianName: "Russisk rotasjon med vekt",
                  primary: "Core", secondary: ["Obliques"], equipment: ["Dumbbells", "Weight Plate"],
                  englishInstruction: "Balance on the sitting bones with the torso leaned slightly back. Hold a weight close to the body, rotate side to side and count each complete rotation deliberately.",
                  norwegianInstruction: "Balanser på setet med overkroppen litt bakoverlent. Hold en manual eller vektskive nær kroppen og roter kontrollert fra side til side."),
            .init(slug: "reverse-crunch", name: "Reverse Crunch", norwegianName: "Omvendt crunch",
                  primary: "Core", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Curl the pelvis toward the ribs while lying on your back and lower slowly without momentum.",
                  norwegianInstruction: "Rull bekkenet mot ribbeina når du ligger på ryggen, og senk rolig uten å svinge."),
            .init(slug: "hanging-leg-raise", name: "Hanging Leg Raise", norwegianName: "Hengende beinhev",
                  primary: "Core", secondary: ["Hip Flexors", "Forearms"], equipment: ["Pull-up Bar"],
                  englishInstruction: "Hang with the shoulders engaged and raise the legs without swinging; lower with control.",
                  norwegianInstruction: "Heng med aktive skuldre og løft beina uten å svinge. Senk rolig ned igjen."),
            .init(slug: "ab-wheel-rollout", name: "Ab Wheel Rollout", norwegianName: "Magehjul",
                  primary: "Core", secondary: ["Shoulders"], equipment: ["Ab Wheel"],
                  englishInstruction: "Start on your knees, roll forwards while keeping the abdomen braced, then return without arching the lower back.",
                  norwegianInstruction: "Start på knærne, rull kontrollert frem med aktiv mage og trekk deg tilbake uten å svaie."),
            .init(slug: "hollow-body-hold", name: "Hollow Body Hold", norwegianName: "Hollow hold",
                  primary: "Core", secondary: ["Hip Flexors"], equipment: ["Bodyweight"],
                  englishInstruction: "Keep the lower back lightly pressed toward the mat with shoulders and legs raised; hold steadily for time.",
                  norwegianInstruction: "Hold korsryggen lett mot gulvet mens skuldre og bein er hevet. Hold stabilt på tid."),
            .init(slug: "free-strength-training", name: "Free Strength Training", norwegianName: "Fri styrketrening",
                  primary: "Core", secondary: [], equipment: ["Free Training"],
                  englishInstruction: "Track an uninterrupted block of strength activity without entering individual exercises. Start and stop the effort timer; this is activity, not a rest.",
                  norwegianInstruction: "Registrer en sammenhengende periode med styrketrening uten å legge inn hver øvelse. Start og stopp tiden; dette er aktivitet, ikke pause."),
            .init(slug: "plank", name: "Plank", norwegianName: "Planke",
                  primary: "Core", secondary: ["Shoulders"], equipment: ["Bodyweight"],
                  englishInstruction: "Brace your abdomen and hold a straight line from head to heel.",
                  norwegianInstruction: "Stram magen og hold en rett linje fra hode til hæl."),
            .init(slug: "side-plank", name: "Side Plank", norwegianName: "Sideplanke",
                  primary: "Core", secondary: ["Shoulders"], equipment: ["Bodyweight"],
                  englishInstruction: "Support yourself on one forearm and keep the hips lifted in a straight line.",
                  norwegianInstruction: "Støtt deg på én underarm og hold hoften løftet i en rett linje."),
            .init(slug: "wall-sit", name: "Wall Sit", norwegianName: "Veggsitt",
                  primary: "Quads", secondary: ["Glutes", "Core"], equipment: ["Bodyweight"],
                  englishInstruction: "Stand with your back against a wall and your feet flat on the floor, about a step forward. Slide down until the hips and knees are at 90 degrees and hold.",
                  norwegianInstruction: "Stå med ryggen mot en vegg og føttene flatt i gulvet, omtrent et steg frem. Skli ned til hofter og knær er i 90 grader og hold stillingen."),
            .init(slug: "dead-bug", name: "Dead Bug", norwegianName: "Dead bug",
                  primary: "Core", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Extend opposite arm and leg while keeping the lower back steady.",
                  norwegianInstruction: "Strekk motsatt arm og bein mens du holder korsryggen stabil."),
            .init(slug: "hanging-knee-raise", name: "Hanging Knee Raise", norwegianName: "Hengende kneløft",
                  primary: "Core", secondary: ["Forearms"], equipment: ["Pull-up Bar"],
                  englishInstruction: "Raise the knees while hanging and avoid swinging.",
                  norwegianInstruction: "Løft knærne mens du henger og unngå å svinge."),
            .init(slug: "cable-crunch", name: "Cable Crunch", norwegianName: "Magecrunch i kabel",
                  primary: "Core", secondary: [], equipment: ["Cable"],
                  englishInstruction: "Curl the ribcage toward the pelvis without pulling with the arms.",
                  norwegianInstruction: "Trekk ribbeina mot bekkenet uten å dra med armene."),
            .init(slug: "pallof-press", name: "Pallof Press", norwegianName: "Pallof press",
                  primary: "Core", secondary: ["Shoulders"], equipment: ["Cable"],
                  englishInstruction: "Press the handle away from the chest and resist rotation.",
                  norwegianInstruction: "Press håndtaket ut fra brystet og motstå rotasjon."),
            .init(slug: "russian-twist", name: "Russian Twist", norwegianName: "Russisk rotasjon",
                  primary: "Core", secondary: [], equipment: ["Bodyweight"],
                  englishInstruction: "Rotate the torso steadily side to side without jerking.",
                  norwegianInstruction: "Roter overkroppen rolig fra side til side uten å rykke."),
            .init(slug: "kettlebell-swing", name: "Kettlebell Swing", norwegianName: "Kettlebell-sving",
                  primary: "Glutes", secondary: ["Hamstrings", "Core"], equipment: ["Kettlebell"],
                  englishInstruction: "Drive the kettlebell with a hip hinge, not by lifting with the arms.",
                  norwegianInstruction: "Sving kettlebellen med hoftekraft fremfor å løfte med armene."),
            .init(slug: "step-up", name: "Box Step-Up", norwegianName: "Step-up på kasse",
                  primary: "Quads", secondary: ["Glutes"], equipment: ["Box", "Dumbbells"],
                  englishInstruction: "Step onto the box through the leading foot and lower carefully.",
                  norwegianInstruction: "Gå opp på kassen ved å presse gjennom fremre fot og gå rolig ned."),
            .init(slug: "burpee", name: "Burpee", norwegianName: "Burpee",
                  primary: "Quads", secondary: ["Chest", "Core"], equipment: ["Bodyweight"],
                  englishInstruction: "Move to the floor and back to standing while keeping the movement controlled.",
                  norwegianInstruction: "Gå eller hopp ned til gulvet og tilbake opp med kontroll."),
            .init(slug: "mountain-climber", name: "Mountain Climber", norwegianName: "Mountain climber",
                  primary: "Core", secondary: ["Shoulders", "Quads"], equipment: ["Bodyweight"],
                  englishInstruction: "Bring the knees forward alternately from a steady plank.",
                  norwegianInstruction: "Trekk knærne vekselvis frem fra en stabil plankeposisjon."),
            .init(slug: "single-leg-romanian-deadlift", name: "Single-Leg Romanian Deadlift", norwegianName: "Ettbeins rumensk markløft",
                  primary: "Hamstrings", secondary: ["Glutes", "Core"], equipment: ["Dumbbells"],
                  englishInstruction: "Hinge on one leg while keeping hips level and the back neutral.",
                  norwegianInstruction: "Bøy i hoften på ett bein med hoftene rette og ryggen nøytral."),
            .init(slug: "seated-dumbbell-press", name: "Seated Dumbbell Press", norwegianName: "Sittende skulderpress",
                  primary: "Shoulders", secondary: ["Triceps"], equipment: ["Dumbbells", "Bench"],
                  englishInstruction: "Sit upright and press dumbbells overhead without excessive back arch.",
                  norwegianInstruction: "Sitt oppreist og press manualene over hodet uten stor svai i ryggen."),
            // Canonical exercise variants used by imported programs. A
            // general movement is not silently identified as a more specific
            // implement/position, e.g. leg curl is not always lying.
            .init(slug: "cable-curl", name: "Cable Curl", norwegianName: "Bicepscurl i kabel",
                  primary: "Biceps", secondary: ["Forearms"], equipment: ["Cable"],
                  englishInstruction: "Keep your elbows stable and curl the cable handle with controlled movement.",
                  norwegianInstruction: "Hold albuene stabile og bøy armene kontrollert mot kabelmotstanden."),
            .init(slug: "chin-up", name: "Chin-Up", norwegianName: "Kroppsheving med underhåndsgrep",
                  primary: "Back", secondary: ["Biceps"], equipment: ["Pull-up Bar"],
                  englishInstruction: "Use an underhand grip, pull upward without swinging and lower under control.",
                  norwegianInstruction: "Bruk underhåndsgrep, trekk deg opp uten å svinge og senk kontrollert."),
            .init(slug: "dumbbell-row", name: "Dumbbell Row", norwegianName: "Roing med manual",
                  primary: "Back", secondary: ["Biceps", "Core"], equipment: ["Dumbbells"],
                  englishInstruction: "Keep a stable hinged torso, row the dumbbell toward the hip and return slowly. Choose the supported or unsupported variation that suits your session.",
                  norwegianInstruction: "Hold overkroppen stabil, trekk manualen mot hoften og senk rolig. Velg støttet eller ustøttet variant etter økten."),
            .init(slug: "leg-curl", name: "Leg Curl", norwegianName: "Lårcurl",
                  primary: "Hamstrings", secondary: [], equipment: ["Leg Curl Machine"],
                  englishInstruction: "Adjust the machine to your body and bend the knees with control. Follow the selected machine's seated or lying setup.",
                  norwegianInstruction: "Tilpass apparatet og bøy knærne kontrollert. Følg oppsettet for sittende eller liggende variant."),
            .init(slug: "lateral-raise-unspecified", name: "Lateral Raise", norwegianName: "Sidehev",
                  primary: "Shoulders", secondary: [], equipment: [],
                  englishInstruction: "Raise the arms to the sides with a controlled range of motion. Use the resistance specified by your session.",
                  norwegianInstruction: "Løft armene kontrollert ut til siden. Bruk motstanden som er angitt for økten."),
            .init(slug: "power-clean", name: "Power Clean", norwegianName: "Styrkevending",
                  primary: "Glutes", secondary: ["Quads", "Back", "Shoulders"], equipment: ["Barbell"],
                  englishInstruction: "Drive from the floor, extend the hips explosively and receive the bar in a stable partial squat. Practice technique with qualified coaching.",
                  norwegianInstruction: "Løft fra gulvet, strekk hoften eksplosivt og ta imot stangen i en stabil halvknebøy. Øv på teknikk med veiledning."),
            .init(slug: "skullcrusher", name: "Skullcrusher", norwegianName: "Liggende tricepspress",
                  primary: "Triceps", secondary: [], equipment: ["Barbell", "Bench"],
                  englishInstruction: "Bend the elbows to lower the weight toward the head, then extend without moving the upper arms excessively.",
                  norwegianInstruction: "Bøy albuene og senk vekten kontrollert mot hodet. Strekk ut armene uten å flytte overarmene unødvendig.")
    ]

    private static let nativeNorwegianNames: [String: String] =
        Dictionary(uniqueKeysWithValues: nativeSeeds.map {
            ("athlth-native-" + $0.slug, $0.norwegianName)
        })

    private static let nativeNorwegianInstructions: [String: [String]] =
        Dictionary(uniqueKeysWithValues: nativeSeeds.map {
            ("athlth-native-" + $0.slug, $0.slug == "weighted-plank"
                ? weightedPlankNorwegianInstructions : (coreCollectionNorwegianSteps[$0.slug] ?? [$0.norwegianInstruction]))
        })

    /// Restore legacy identities solely for old plans and workout history.
    /// They remain excluded by isRetiredOriginalCoreSlug from every picker;
    /// no extra visible duplicate exercise is introduced for new users.
    private static var historicalCoreExercises: [ExerciseLibraryEntry] {
        originalCoreSlugs.map { slug in
            let artwork = nativeArtworkPair(for: slug, in: originalArtworkIndex)
            let name = slug.replacingOccurrences(of: "athlth-core-", with: "")
                .split(separator: "-").map { $0.capitalized }.joined(separator: " ")
            let id = stableUUID(for: "athlth-core:" +
                slug.replacingOccurrences(of: "athlth-core-", with: ""))
            let instructions = norwegianCoreInstructions[slug] ?? []
            let exercise = Exercise(
                id: id, origin: .publicCatalog, ownerID: nil,
                name: name, instructions: instructions,
                primaryMuscles: ["Core"], secondaryMuscles: [],
                equipment: ["Bodyweight"], imageURL: nil,
                isVisibleOutsideOwnerLibrary: false
            )
            return ExerciseLibraryEntry(
                id: id, exercise: exercise, source: .athlthCatalog,
                sourceIdentifier: slug, summary: instructions.joined(separator: " "),
                tips: [], category: "core", difficulty: "All levels",
                bodyPart: "Core", imageStartURL: artwork?.start, imagePeakURL: artwork?.peak
            )
        }
    }

    private static var nativeATHLTHExercises: [ExerciseLibraryEntry] {
        nativeSeeds.map { seed in
            let id = stableUUID(for: "athlth-native:" + seed.slug)
            let sourceID = "athlth-native-" + seed.slug
            let isWeightedPlank = seed.slug == "weighted-plank"
            let artwork = nativeArtworkPair(for: sourceID, in: originalArtworkIndex)
            let front = artwork?.start
                ?? (isWeightedPlank ? Bundle.main.url(forResource: "athlth-weighted-plank-front", withExtension: "webp") : nil)
            let side = artwork?.peak
                ?? (isWeightedPlank ? Bundle.main.url(forResource: "athlth-weighted-plank-side", withExtension: "webp") : nil)
            let exercise = Exercise(
                id: id,
                origin: .publicCatalog,
                ownerID: nil,
                name: seed.name,
                instructions: isWeightedPlank ? weightedPlankEnglishInstructions : (coreCollectionEnglishSteps[seed.slug] ?? [seed.englishInstruction]),
                primaryMuscles: [seed.primary],
                secondaryMuscles: seed.secondary,
                equipment: seed.equipment,
                imageURL: front,
                isVisibleOutsideOwnerLibrary: true
            )
            return ExerciseLibraryEntry(
                id: id,
                exercise: exercise,
                source: .athlthCatalog,
                sourceIdentifier: sourceID,
                summary: seed.englishInstruction,
                tips: coreCollectionTips[seed.slug].map { [$0.english] } ?? [],
                category: ["treadmill-walking", "incline-treadmill-running", "hill-running", "hill-walking", "stair-running", "stair-walking"].contains(seed.slug) ? "cardio" : expandedExerciseMetadata[seed.slug]?.category ?? ((isWeightedPlank || coreCollectionDifficulty[seed.slug] != nil) ? "core" : "strength"),
                difficulty: expandedExerciseMetadata[seed.slug]?.difficulty ?? coreCollectionDifficulty[seed.slug] ?? (isWeightedPlank ? "Intermediate" : "All levels"),
                bodyPart: seed.primary,
                imageStartURL: front,
                imagePeakURL: side
            )
        }
    }

    private static var fallbackATHLTHExercises:
        [ExerciseLibraryEntry] {
        let values:
            [(UUID, String, String, [String], [String], [String])] = [
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000001")!,
                    "SkiErg",
                    "Full-body ski ergometer station for sustained pulling power and aerobic output.",
                    ["Back", "Core"],
                    ["Shoulders", "Arms", "Glutes"],
                    ["SkiErg"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000002")!,
                    "Sled Push",
                    "Heavy horizontal push performed over a prescribed distance.",
                    ["Quads", "Glutes"],
                    ["Calves", "Core"],
                    ["Sled"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000003")!,
                    "Sled Pull",
                    "Rope sled pull combining posterior-chain, back and grip endurance.",
                    ["Back", "Glutes"],
                    ["Biceps", "Core", "Hamstrings"],
                    ["Sled", "Rope"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000004")!,
                    "Burpee Broad Jump",
                    "Chest-to-floor burpee followed by a two-foot broad jump.",
                    ["Quads", "Glutes", "Chest", "Core"],
                    ["Shoulders", "Calves"],
                    ["Bodyweight"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000005")!,
                    "Rowing",
                    "Indoor rowing station performed for distance.",
                    ["Back", "Quads"],
                    ["Glutes", "Hamstrings", "Arms", "Core"],
                    ["RowErg"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000006")!,
                    "Farmers Carry",
                    "Loaded carry with one implement in each hand.",
                    ["Forearms", "Core"],
                    ["Upper Back", "Shoulders", "Glutes"],
                    ["Kettlebells", "Dumbbells"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000007")!,
                    "Sandbag Walking Lunge",
                    "Alternating walking lunges performed while carrying a sandbag.",
                    ["Quads", "Glutes"],
                    ["Hamstrings", "Core"],
                    ["Sandbag"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000008")!,
                    "Wall Ball",
                    "Squat-to-throw movement using a medicine ball and wall target.",
                    ["Quads", "Glutes"],
                    ["Shoulders", "Core"],
                    ["Medicine Ball", "Wall Target"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000009")!,
                    "Stationary Lunge",
                    "Alternating in-place lunges for repetitions.",
                    ["Quads", "Glutes"],
                    ["Hamstrings", "Core"],
                    ["Bodyweight"]
                ),
                (
                    UUID(uuidString: "C2000000-0000-0000-0000-000000000010")!,
                    "Hand-Release Push-Up",
                    "Push-up variation with a brief hand release at the bottom.",
                    ["Chest", "Triceps"],
                    ["Shoulders", "Core"],
                    ["Bodyweight"]
                )
            ]

        return values.map {
            id, name, summary, primary, secondary, equipment in
            let sourceID = "athlth:" + name.lowercased().replacingOccurrences(of: " ", with: "-")
            let artwork = nativeArtworkPair(for: sourceID, in: originalArtworkIndex)
            let exercise = Exercise(
                id: id,
                origin: .publicCatalog,
                ownerID: nil,
                name: name,
                instructions: [],
                primaryMuscles: primary,
                secondaryMuscles: secondary,
                equipment: equipment,
                imageURL: artwork?.start,
                isVisibleOutsideOwnerLibrary: true
            )

            return ExerciseLibraryEntry(
                id: id,
                exercise: exercise,
                source: .athlthCatalog,
                sourceIdentifier: sourceID,
                summary: summary,
                tips: [],
                category: "functional",
                difficulty: "All levels",
                bodyPart: primary.first,
                imageStartURL: artwork?.start,
                imagePeakURL: artwork?.peak
            )
        }
    }

    private static var storageDirectory: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("ATHLTH", isDirectory: true)
            .appendingPathComponent("ExerciseLibrary", isDirectory: true)
    }

    private static var repDBCacheURL: URL? {
        storageDirectory?.appendingPathComponent(
            "repdb-exercises-cache.json",
            isDirectory: false
        )
    }

    private static var customExercisesURL: URL? {
        storageDirectory?.appendingPathComponent(
            "custom-exercises.json",
            isDirectory: false
        )
    }

    static var customMediaDirectory: URL? {
        storageDirectory?.appendingPathComponent(
            "CustomMedia",
            isDirectory: true
        )
    }

    private static func stableUUID(for string: String) -> UUID {
        let digest = SHA256.hash(data: Data(string.utf8))
        let hex = digest.prefix(16)
            .map { String(format: "%02x", $0) }
            .joined()

        let value =
            "\(hex.prefix(8))-" +
            "\(hex.dropFirst(8).prefix(4))-" +
            "\(hex.dropFirst(12).prefix(4))-" +
            "\(hex.dropFirst(16).prefix(4))-" +
            "\(hex.dropFirst(20).prefix(12))"

        return UUID(uuidString: value) ?? UUID()
    }
}

enum ExerciseLibraryError: LocalizedError {
    case invalidDataset
    case httpStatus(Int)
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidDataset:
            return "RepDB sent an incomplete exercise catalog. Your saved catalog is unchanged."
        case .httpStatus(let status):
            return "RepDB exercise library returned HTTP \(status)."
        case .storageUnavailable:
            return "ATHLTH could not store the custom exercise media."
        }
    }
}


private struct RepDBDataset: Decodable, Sendable {
    let count: Int?
    let exercises: [RepDBExercise]
}

private struct RepDBExercise: Decodable, Sendable {
    let id: String
    let nameEnglish: String
    let descriptionEnglish: String?
    let instructionsEnglish: [String]?
    let tipsEnglish: [String]?
    let category: String?
    let difficulty: String?
    let equipment: String?
    let bodyPart: String?
    let primaryMuscles: [String]?
    let secondaryMuscles: [String]?
    let goals: [String]?
    let images: RepDBImages?

    enum CodingKeys: String, CodingKey {
        case id
        case nameEnglish = "name_en"
        case descriptionEnglish = "description_en"
        case instructionsEnglish = "instructions_en"
        case tipsEnglish = "tips_en"
        case category
        case difficulty
        case equipment
        case bodyPart = "body_part"
        case primaryMuscles = "primary_muscles"
        case secondaryMuscles = "secondary_muscles"
        case goals
        case images
    }
}

private struct RepDBImages: Decodable, Sendable {
    let flat: RepDBFlatImages?
}

private struct RepDBFlatImages: Decodable, Sendable {
    let start: String?
    let peak: String?
    let main: String?
}

private extension String {
    var humanizedRepDB: String {
        replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.capitalized }
            .joined(separator: " ")
    }
}

private extension Array where Element == String {
    var cleanExerciseStrings: [String] {
        self
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
