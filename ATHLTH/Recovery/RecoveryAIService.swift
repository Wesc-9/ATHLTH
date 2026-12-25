import CryptoKit
import Foundation
import Supabase

struct RecoveryAIMuscleInput: Codable, Hashable {
    let name: String
    let recoveryPercent: Int
    let status: String
    let completedSets: Int
}

struct RecoveryAICheckIn: Codable, Hashable {
    let energy: Int?
    let stress: Int?
    let overallSoreness: Int?
    let motivation: Int?
}

struct RecoveryAIContext: Codable, Hashable {
    let recoveryScore: Int?
    let recoveryState: String
    let recoveryDetail: String
    let sleepSeconds: Double?
    let baselineSleepSeconds: Double?
    let hrvMilliseconds: Double?
    let baselineHRVMilliseconds: Double?
    let restingHeartRate: Double?
    let baselineRestingHeartRate: Double?
    let yesterdayTrainingMinutes: Double
    let acuteTrainingMinutes: Double
    let chronicWeeklyAverageMinutes: Double?
    let muscles: [RecoveryAIMuscleInput]
    let checkIn: RecoveryAICheckIn
    /// Optional for compatibility with older local Coach snapshots.
    var evidence: ATHLTHCoachHealthEvidence? = nil
}


extension RecoveryAIContext {
    // Deliberately empty health context for ordinary Coach questions.
    // This is the default for every request unless the user explicitly
    // confirms health-data sharing for that one message.
    static var withoutHealthData: RecoveryAIContext {
        RecoveryAIContext(
            recoveryScore: nil,
            recoveryState: ATHLTHLocalization.choose(english: "Not shared", norwegian: "Ikke delt"),
            recoveryDetail: "Health data was not shared for this question.",
            sleepSeconds: nil,
            baselineSleepSeconds: nil,
            hrvMilliseconds: nil,
            baselineHRVMilliseconds: nil,
            restingHeartRate: nil,
            baselineRestingHeartRate: nil,
            yesterdayTrainingMinutes: 0,
            acuteTrainingMinutes: 0,
            chronicWeeklyAverageMinutes: nil,
            muscles: [],
            checkIn: RecoveryAICheckIn(
                energy: nil,
                stress: nil,
                overallSoreness: nil,
                motivation: nil
            )
        )
    }
}

struct RecoveryAIFactor: Codable, Hashable, Identifiable {
    var id: String { title + detail }

    let title: String
    let detail: String
    let impact: String
}

struct RecoveryAISuggestion: Codable, Hashable {
    let title: String
    let subtitle: String
    let reason: String
}

struct RecoveryAIInsight: Codable, Hashable {
    let headline: String
    let summary: String
    let factors: [RecoveryAIFactor]
    let suggestion: RecoveryAISuggestion
    let quickQuestions: [String]
}

enum RecoveryCoachMessageRole:
    String,
    Codable,
    Hashable {
    case user
    case assistant
}

/// A structured Coach suggestion, not a persisted workout or plan. The
/// athlete must review and approve any changes to ATHLTH training data.
struct RecoveryCoachProposalStep: Codable, Hashable {
    let title: String
    let phase: String
    let minutes: Int
    let sets: Int
    let repetitions: Int
    let restSeconds: Int
}

struct RecoveryCoachProposal: Codable, Hashable {
    let kind: String
    let title: String
    let summary: String
    let activity: String
    let durationMinutes: Int
    let weekCount: Int
    let sessionsPerWeek: Int
    let steps: [RecoveryCoachProposalStep]

    var isWorkout: Bool { kind == "workout" }
    var isPlan: Bool { kind == "plan" }
}

struct RecoveryCoachMessage:
    Identifiable,
    Codable,
    Hashable {
    let id: UUID
    let role: RecoveryCoachMessageRole
    let text: String
    let createdAt: Date
    let proposal: RecoveryCoachProposal?
    /// Only the already staged, version-checked plan proposal may be shown.
    /// These optional identifiers keep old saved chat messages compatible.
    let planReviewPlanID: UUID?
    let planReviewPlanVersion: Int?
    var planIntake: ATHLTHCoachChatPlanIntake? = nil
    var chatPlanDraft: ATHLTHCoachChatPlanDraft? = nil
    var workoutIntake: ATHLTHCoachChatWorkoutIntake? = nil
    var workoutDrafts: [ATHLTHCoachChatWorkoutDraft]? = nil
    var localPlanReview: ATHLTHCoachLocalPlanReview? = nil
    var followUpQuestions: [String]? = nil
    var evidenceIDs: [String]? = nil
    var evidencePolicyVersion: String? = nil
    var personalDistanceAssessment: Bool? = nil
    /// Made without any health or training data, so the coach may read it
    /// again to explain more. Missing on older messages, which counts as no.
    var isGeneralAnswer: Bool? = nil

    init(
        id: UUID = UUID(),
        role: RecoveryCoachMessageRole,
        text: String,
        createdAt: Date = Date(),
        proposal: RecoveryCoachProposal? = nil,
        planReviewPlanID: UUID? = nil,
        planReviewPlanVersion: Int? = nil,
        planIntake: ATHLTHCoachChatPlanIntake? = nil,
        chatPlanDraft: ATHLTHCoachChatPlanDraft? = nil,
        workoutIntake: ATHLTHCoachChatWorkoutIntake? = nil,
        workoutDrafts: [ATHLTHCoachChatWorkoutDraft]? = nil,
        localPlanReview: ATHLTHCoachLocalPlanReview? = nil,
        followUpQuestions: [String]? = nil,
        evidenceIDs: [String]? = nil,
        evidencePolicyVersion: String? = nil,
        personalDistanceAssessment: Bool? = nil,
        isGeneralAnswer: Bool? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.createdAt = createdAt
        self.proposal = proposal
        self.planReviewPlanID = planReviewPlanID
        self.planReviewPlanVersion = planReviewPlanVersion
        self.planIntake = planIntake
        self.chatPlanDraft = chatPlanDraft
        self.workoutIntake = workoutIntake
        self.workoutDrafts = workoutDrafts
        self.localPlanReview = localPlanReview
        self.followUpQuestions = followUpQuestions
        self.evidenceIDs = evidenceIDs
        self.evidencePolicyVersion = evidencePolicyVersion
        self.personalDistanceAssessment = personalDistanceAssessment
        self.isGeneralAnswer = isGeneralAnswer
    }
}

extension RecoveryCoachMessage {
    static func answerToContinue(in history: [RecoveryCoachMessage]) -> String? {
        guard let last = history.last, last.role == .assistant, last.isGeneralAnswer == true else { return nil }
        return String(last.text.prefix(1200))
    }
}

struct RecoveryCoachReply: Hashable {
    let answer: String
    let quickQuestions: [String]
    let proposal: RecoveryCoachProposal?
    var evidenceIDs: [String]? = nil
    /// A real answer without personal data, not a "try something else" text.
    var isGeneralAnswer = false
}

struct RecoveryCoachConversationState:
    Codable,
    Hashable {
    var messages: [RecoveryCoachMessage]
    var quickQuestions: [String]
    var contextSignature: String?
}

// Separate, versioned first-use consent for automatic Insights AI.
// Legacy HealthKit/AI settings never authorize third-party processing.
struct RecoveryInsightAIConsentRecord: Codable, Equatable {
    let version: Int
    let decidedAt: Date
    let authorizedAt: Date?

    var allowsExternalHealthProcessing: Bool {
        authorizedAt != nil
    }
}

enum RecoveryInsightAIConsentPreferences {
    private static let version = 1

    private static func key(userID: UUID) -> String {
        "athlth.insights.externalAIHealthConsent.v1.\(userID.uuidString)"
    }

    static func load(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> RecoveryInsightAIConsentRecord? {
        guard let data = defaults.data(forKey: key(userID: userID)),
              let record = try? JSONDecoder().decode(
                  RecoveryInsightAIConsentRecord.self,
                  from: data
              ),
              record.version == version
        else {
            return nil
        }
        return record
    }

    static func isAuthorized(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> Bool {
        load(userID: userID, defaults: defaults)?
            .allowsExternalHealthProcessing == true
    }

    @discardableResult
    static func decide(
        userID: UUID,
        allowExternalHealthProcessing: Bool,
        defaults: UserDefaults = .standard
    ) -> RecoveryInsightAIConsentRecord {
        let prior = load(userID: userID, defaults: defaults)
        let record = RecoveryInsightAIConsentRecord(
            version: version,
            decidedAt: Date(),
            authorizedAt: allowExternalHealthProcessing
                ? (prior?.authorizedAt ?? Date())
                : nil
        )
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: key(userID: userID))
        }
        // A fresh decision must not retain a legacy, backed-up AI cache.
        clearCachedInsight(userID: userID, defaults: defaults)
        return record
    }

    static func clearCachedInsight(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) {
        // Remove legacy defaults cache and encrypted, non-backed-up files.
        for language in ["nb", "en"] {
            defaults.removeObject(
                forKey: "athlth.recoveryAIInsight.\(userID.uuidString).\(language)"
            )
            UserDefaults.standard.removeObject(
                forKey: "athlth.recoveryAIInsight.\(userID.uuidString).\(language)"
            )
        }
        RecoveryInsightProtectedCache.remove(userID: userID)
    }

    static func removeForDeletedAccount(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) {
        defaults.removeObject(forKey: key(userID: userID))
        clearCachedInsight(userID: userID, defaults: defaults)
    }
}

enum RecoveryInsightAIConsentError: LocalizedError {
    case notAuthorized

    var errorDescription: String? {
        ATHLTHLocalization.choose(
            english: "Allow private AI health insights before using your health context.",
            norwegian: "Tillat privat AI-helseinnsikt før helseinformasjonen brukes."
        )
    }
}

// Derived AI health insights should never be stored in backed-up defaults.
private enum RecoveryInsightProtectedCache {
    private static func fileURL(
        userID: UUID,
        language: String
    ) -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        return base.appendingPathComponent(
            "recovery-insight-\(userID.uuidString)-\(language).json"
        )
    }

    static func load(userID: UUID, language: String) -> Data? {
        guard let url = fileURL(
            userID: userID,
            language: language
        ) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func save(
        _ data: Data,
        userID: UUID,
        language: String
    ) {
        guard let url = fileURL(
            userID: userID,
            language: language
        ) else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(
                to: url,
                options: [.atomic, .completeFileProtection]
            )
            var protectedURL = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try protectedURL.setResourceValues(values)
        } catch {
            // If protection or backup exclusion fails, keep no cache.
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func remove(userID: UUID) {
        for language in ["nb", "en"] {
            if let url = fileURL(
                userID: userID, language: language
            ) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

private struct RecoveryAIInsightCacheEntry: Codable {
    let signature: String
    let createdAt: Date
    let insight: RecoveryAIInsight
}

private struct RecoveryAICacheMuscle: Codable {
    let name: String
    let completedSets: Int
}

private struct RecoveryAICacheSignature: Codable {
    let recoveryScore: Int?
    let recoveryState: String
    let sleepSeconds: Double?
    let baselineSleepSeconds: Double?
    let hrvMilliseconds: Double?
    let baselineHRVMilliseconds: Double?
    let restingHeartRate: Double?
    let baselineRestingHeartRate: Double?
    let yesterdayTrainingMinutes: Double
    let acuteTrainingMinutes: Double
    let chronicWeeklyAverageMinutes: Double?
    let muscles: [RecoveryAICacheMuscle]
    let checkIn: RecoveryAICheckIn
}

enum RecoveryCoachInboxPreferences {
    private static func pinKey(
        userID: UUID
    ) -> String {
        "athlth.recoveryCoach.inboxPinned." +
        userID.uuidString
    }

    static func isPinned(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> Bool {
        let key = pinKey(userID: userID)

        guard defaults.object(
            forKey: key
        ) != nil
        else {
            // Coach starts pinned for every account,
            // but the user can explicitly unpin it.
            return true
        }

        return defaults.bool(
            forKey: key
        )
    }

    static func setPinned(
        _ pinned: Bool,
        userID: UUID,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(
            pinned,
            forKey:
                pinKey(
                    userID: userID
                )
        )
    }
}

// Account-scoped, versioned record of the user's explicit Coach choices.
// An existing Apple Health permission or a global insights preference never
// counts as permission to disclose health data in this separate AI chat.
struct RecoveryCoachConsentRecord: Codable, Equatable {
    let version: Int
    let aiApprovedAt: Date
    let healthApprovedAt: Date?

    var healthSharingAllowed: Bool {
        healthApprovedAt != nil
    }
}

enum RecoveryCoachConsentPreferences {
    private static let version = 1

    private static func key(userID: UUID) -> String {
        "athlth.recoveryCoach.aiConsent.v1.\(userID.uuidString)"
    }

    static func load(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> RecoveryCoachConsentRecord? {
        guard let data = defaults.data(forKey: key(userID: userID)),
              let value = try? JSONDecoder().decode(
                  RecoveryCoachConsentRecord.self, from: data
              ),
              value.version == version
        else {
            return nil
        }
        return value
    }

    @discardableResult
    static func approve(
        userID: UUID,
        healthSharingAllowed: Bool,
        defaults: UserDefaults = .standard
    ) -> RecoveryCoachConsentRecord {
        let previous = load(userID: userID, defaults: defaults)
        let record = RecoveryCoachConsentRecord(
            version: version,
            aiApprovedAt: previous?.aiApprovedAt ?? Date(),
            healthApprovedAt: healthSharingAllowed
                ? (previous?.healthApprovedAt ?? Date())
                : nil
        )
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: key(userID: userID))
        }
        return record
    }

    static func revoke(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) {
        defaults.removeObject(forKey: key(userID: userID))
        // Full AI revocation also removes the separately recorded
        // continuous-sharing preference.
        RecoveryCoachHealthSharingPreferences.revoke(
            userID: userID, defaults: defaults
        )
    }
}

// A separate, account-scoped v2 preference for future continuous health
// sharing. Legacy Coach/HealthKit consent NEVER opts users into this mode.
enum RecoveryCoachHealthSharingError: LocalizedError {
    case automaticUnavailable

    var errorDescription: String? {
        switch self {
        case .automaticUnavailable:
            return ATHLTHLocalization.choose(
                english: "Automatic health sharing is not available yet.",
                norwegian: "Automatisk deling av helsedata er ikke tilgjengelig ennå."
            )
        }
    }
}

enum RecoveryCoachHealthSharingMode: String, Codable, Equatable {
    case off
    case confirmEveryQuestion
    case automatic
}

struct RecoveryCoachHealthSharingRecord: Codable, Equatable {
    let version: Int
    let mode: RecoveryCoachHealthSharingMode
    let changedAt: Date
    let automaticConsentAt: Date?
}

enum RecoveryCoachHealthSharingPreferences {
    private static let version = 2

    // RELEASE SAFETY GATE. Keep false until provider agreements, transfers, retention,
    // deletion and DPIA assessment are reviewed and the app has been
    // explicitly approved for automatic health-data transmission.
    // Do not make this remote-configurable without a separate release review.
    static let automaticTransferApprovedForRelease = false

    private static func key(userID: UUID) -> String {
        "athlth.recoveryCoach.healthSharing.v2.\(userID.uuidString)"
    }

    static func load(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> RecoveryCoachHealthSharingRecord? {
        guard let data = defaults.data(forKey: key(userID: userID)),
              let saved = try? JSONDecoder().decode(
                RecoveryCoachHealthSharingRecord.self, from: data
              ),
              saved.version == version
        else { return nil }
        return saved
    }

    static func effectiveMode(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> RecoveryCoachHealthSharingMode {
        guard RecoveryCoachConsentPreferences.load(
            userID: userID, defaults: defaults
        )?.healthSharingAllowed == true else { return .off }

        // Old consent was one-question-only, never continuous.
        guard let saved = load(userID: userID, defaults: defaults) else {
            return .confirmEveryQuestion
        }

        if saved.mode == .automatic {
            return automaticTransferApprovedForRelease &&
                saved.automaticConsentAt != nil
                ? .automatic : .confirmEveryQuestion
        }
        return saved.mode
    }

    @discardableResult
    static func save(
        userID: UUID,
        requestedMode: RecoveryCoachHealthSharingMode,
        defaults: UserDefaults = .standard
    ) -> RecoveryCoachHealthSharingRecord {
        let healthApproved = RecoveryCoachConsentPreferences.load(
            userID: userID, defaults: defaults
        )?.healthSharingAllowed == true
        // Fail closed: a premature/invalid automatic selection never grants
        // ongoing sharing, even if a caller bypasses the UI.
        let chosen: RecoveryCoachHealthSharingMode
        if !healthApproved {
            chosen = .off
        } else if requestedMode == .automatic &&
                  !automaticTransferApprovedForRelease {
            chosen = .confirmEveryQuestion
        } else {
            chosen = requestedMode
        }

        let previous = load(userID: userID, defaults: defaults)
        let record = RecoveryCoachHealthSharingRecord(
            version: version,
            mode: chosen,
            changedAt: Date(),
            automaticConsentAt: chosen == .automatic
                ? (previous?.automaticConsentAt ?? Date()) : nil
        )
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: key(userID: userID))
        }
        return record
    }

    static func canAutomaticallyShare(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) -> Bool {
        automaticTransferApprovedForRelease &&
            effectiveMode(userID: userID, defaults: defaults) == .automatic
    }

    static func revoke(
        userID: UUID,
        defaults: UserDefaults = .standard
    ) {
        defaults.removeObject(forKey: key(userID: userID))
    }
}

enum RecoveryCoachConversationPersistence {
    private static let maxStoredMessages = 200

    static func load(
        userID: UUID
    ) -> RecoveryCoachConversationState? {
        let url = conversationURL(
            userID: userID
        )

        guard let data =
                try? Data(contentsOf: url)
        else {
            return nil
        }

        return try? JSONDecoder().decode(
            RecoveryCoachConversationState.self,
            from: data
        )
    }

    static func save(
        _ state: RecoveryCoachConversationState,
        userID: UUID
    ) {
        let trimmed =
            RecoveryCoachConversationState(
                messages:
                    Array(
                        state.messages
                            .suffix(
                                maxStoredMessages
                            )
                    ),
                quickQuestions:
                    Array(
                        state.quickQuestions
                            .prefix(3)
                    ),
                contextSignature:
                    state.contextSignature
            )

        guard let data =
                try? JSONEncoder()
                    .encode(trimmed)
        else {
            return
        }

        let url =
            conversationURL(
                userID: userID
            )

        do {
            try FileManager.default
                .createDirectory(
                    at:
                        url
                            .deletingLastPathComponent(),
                    withIntermediateDirectories:
                        true
                )
            // Conversations may include health information voluntarily
            // entered by the user. Protect them while the device is locked
            // and keep this device-only cache out of system backups.
            try data.write(
                to: url,
                options: [.atomic, .completeFileProtection]
            )
            var protectedURL = url
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try protectedURL.setResourceValues(resourceValues)
        } catch {
            return
        }
    }

    static func delete(userID: UUID) {
        let url = conversationURL(userID: userID)
        try? FileManager.default.removeItem(at: url)
    }

    private static func conversationURL(
        userID: UUID
    ) -> URL {
        let language =
            ATHLTHLocalization.isNorwegian
                ? "nb"
                : "en"

        let directory =
            FileManager.default
                .urls(
                    for: .applicationSupportDirectory,
                    in: .userDomainMask
                )
                .first ??
            URL(
                fileURLWithPath:
                    NSTemporaryDirectory(),
                isDirectory: true
            )

        return directory
            .appendingPathComponent(
                "ATHLTH",
                isDirectory: true
            )
            .appendingPathComponent(
                "recovery-coach-\(userID.uuidString)-\(language).json",
                isDirectory: false
            )
    }
}

@MainActor
final class RecoveryAIService {
    private let client: SupabaseClient

    init(
        client: SupabaseClient = SupabaseEnvironment.client
    ) {
        self.client = client
    }

    func generate(
        _ context: RecoveryAIContext,
        authorizedUserID: UUID,
        bypassCache: Bool = false
    ) async throws -> RecoveryAIInsight {
        // View state alone cannot authorize a third-party upload.
        guard client.auth.currentUser?.id == authorizedUserID,
              RecoveryInsightAIConsentPreferences.isAuthorized(
                userID: authorizedUserID
              ) else {
            throw RecoveryInsightAIConsentError.notAuthorized
        }

        let signature =
            try Self.cacheSignature(
                for: context
            )
        let language =
            ATHLTHLocalization.isNorwegian
                ? "nb"
                : "en"

        if !bypassCache,
           let data = RecoveryInsightProtectedCache.load(
               userID: authorizedUserID,
               language: language
           ),
           let cached = try? JSONDecoder().decode(
               RecoveryAIInsightCacheEntry.self,
               from: data
           ),
           cached.signature == "private-v1:" + signature,
           Date().timeIntervalSince(cached.createdAt) <
                6 * 60 * 60 {
            ATHLTHPerformance.event(
                "RecoveryAICacheHit"
            )
            return cached.insight
        }

        ATHLTHPerformance.event(
            "RecoveryAICacheMiss"
        )

        let insight = try await ATHLTHPrivateHealthInsights.recovery(context,
            norwegian: ATHLTHLocalization.isNorwegian)

        // Consent may have been withdrawn during the network request.
        // Never cache or present a revoked health-based insight.
        guard client.auth.currentUser?.id == authorizedUserID,
              RecoveryInsightAIConsentPreferences.isAuthorized(
                userID: authorizedUserID
              ) else {
            throw RecoveryInsightAIConsentError.notAuthorized
        }

        if let data = try? JSONEncoder().encode(
            RecoveryAIInsightCacheEntry(
                signature: "private-v1:" + signature,
                createdAt: Date(),
                insight: insight
            )
        ) {
            RecoveryInsightProtectedCache.save(
                data,
                userID: authorizedUserID,
                language: language
            )
        }

        return insight
    }

    static func cacheSignature(
        for context: RecoveryAIContext
    ) throws -> String {
        // Passive time progression must not invalidate the six-hour cache.
        // Muscle recovery percentage/status are time-derived, so the cache
        // key keeps only muscle identity + completed load. New Health data,
        // new workouts and new check-ins still change the signature.
        let stableContext =
            RecoveryAICacheSignature(
                recoveryScore:
                    context.recoveryScore,
                recoveryState:
                    context.recoveryState,
                sleepSeconds:
                    context.sleepSeconds,
                baselineSleepSeconds:
                    context.baselineSleepSeconds,
                hrvMilliseconds:
                    context.hrvMilliseconds,
                baselineHRVMilliseconds:
                    context.baselineHRVMilliseconds,
                restingHeartRate:
                    context.restingHeartRate,
                baselineRestingHeartRate:
                    context.baselineRestingHeartRate,
                yesterdayTrainingMinutes:
                    context.yesterdayTrainingMinutes,
                acuteTrainingMinutes:
                    context.acuteTrainingMinutes,
                chronicWeeklyAverageMinutes:
                    context.chronicWeeklyAverageMinutes,
                muscles:
                    context.muscles.map {
                        RecoveryAICacheMuscle(
                            name: $0.name,
                            completedSets:
                                $0.completedSets
                        )
                    },
                checkIn:
                    context.checkIn
            )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data =
            try encoder.encode(
                stableContext
            )
        return SHA256.hash(data: data)
            .map {
                String(
                    format: "%02x",
                    $0
                )
            }
            .joined()
    }

    func ask(
        _ question: String,
        context: RecoveryAIContext,
        history: [RecoveryCoachMessage],
        shareHealthData: Bool = false,
        shareHealthAutomatically: Bool = false,
        coachStrengthContext: ATHLTHCoachStrengthIntelligence.Snapshot? = nil,
        coachRunningContext: ATHLTHCoachRunningIntelligence.Snapshot? = nil,
        coachTrainingContext: ATHLTHCoachTrainingContext.Snapshot? = nil,
        coachWeekReview: ATHLTHTrainingWeekReview.Snapshot? = nil
    ) async throws -> RecoveryCoachReply {
        // Defense in depth: a caller cannot use an unreleased automatic
        // mode even if the UI check is bypassed.
        if shareHealthAutomatically &&
            !RecoveryCoachHealthSharingPreferences
                .automaticTransferApprovedForRelease {
            throw RecoveryCoachHealthSharingError.automaticUnavailable
        }

        // Private mode does not send free-text questions or health context
        // to the existing external provider. Existing user consent still gates
        // health access; it is never treated as consent for a new transfer.
        guard let owner = client.auth.currentUser?.id,
              let consent = RecoveryCoachConsentPreferences.load(userID: owner),
              !shareHealthData || (consent.healthSharingAllowed &&
                RecoveryCoachHealthSharingPreferences.effectiveMode(userID: owner) != .off) else {
            throw RecoveryInsightAIConsentError.notAuthorized
        }
        // User-authored questions are eligible for context. Of the coach's own
        // replies only the latest is, and only when it was made without any
        // health or training data.
        // Scoped reviews pass an empty history at the call site.
        let recentQuestions = shareHealthData ? [] : history.suffix(8)
            .filter { $0.role == .user && $0.text.count <= 1000 && !ATHLTHCoachSmallTalk.isSmallTalk($0.text) }
            .suffix(3).map { String($0.text.prefix(350)) }
        let previousAnswer = shareHealthData ? nil : RecoveryCoachMessage.answerToContinue(in: history)
        let norwegian = ATHLTHCoachMessageLanguage.responseCode(for: question) != "en"
        let reply: RecoveryCoachReply
        if shareHealthData {
            // These snapshots are already calculated locally. Do not discard
            // them or ask a model to invent interpretations or measurements.
            let answer = ATHLTHPrivateHealthInsights.trainingReview(
                recovery: context == .withoutHealthData ? nil : context,
                strength: coachStrengthContext, running: coachRunningContext,
                training: coachTrainingContext, norwegian: norwegian, weekReview: coachWeekReview)
            reply = RecoveryCoachReply(answer: answer, quickQuestions: [], proposal: nil)
        } else {
            reply = try await ATHLTHPrivateHealthInsights.coach(
                question: question, context: nil, norwegian: norwegian,
                recentQuestions: recentQuestions, previousAnswer: previousAnswer)
        }
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner,
              let current = RecoveryCoachConsentPreferences.load(userID: owner),
              !shareHealthData || (current.healthSharingAllowed &&
                RecoveryCoachHealthSharingPreferences.effectiveMode(userID: owner) != .off) else {
            throw RecoveryInsightAIConsentError.notAuthorized
        }
        return reply
    }
}
