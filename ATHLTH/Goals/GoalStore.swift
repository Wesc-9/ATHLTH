import Foundation

@MainActor
final class GoalStore: ObservableObject {
    @Published private(set) var goals: [ATHLTHGoal] = []

    private var accountID: UUID?
    var ownerAccountID: UUID? { accountID }
    @Published private(set) var hasLegacyGoals = false

    init() {}

    func switchAccount(_ userID: UUID?) {
        guard accountID != userID else { return }
        accountID = userID
        let stored = userID.flatMap { AccountLocalStorage.read([ATHLTHGoal].self, name: "goals", userID: $0) } ?? []
        goals = stored.map(\.privateCopy)
        if let userID, stored != goals {
            AccountLocalStorage.write(goals, name: "goals", userID: userID)
        }
        hasLegacyGoals = userID != nil && UserDefaults.standard.string(forKey: "legacy.goalsClaimedBy") == nil && !Self.loadGoals().isEmpty
    }

    func restoreLegacyGoals() {
        guard let accountID, hasLegacyGoals else { return }
        let ids = Set(goals.map(\.id))
        goals += Self.loadGoals().filter { !ids.contains($0.id) }.map(\.privateCopy)
        normalizePrimaryGoal()
        persist()
        UserDefaults.standard.set(accountID.uuidString, forKey: "legacy.goalsClaimedBy")
        hasLegacyGoals = false
    }

    var activeGoals: [ATHLTHGoal] {
        goals
            .filter { ($0.status == .active || $0.status == .paused) && $0.isPlanSleepGoal != true }
            .sorted {
                if $0.isPrimary != $1.isPrimary { return $0.isPrimary && !$1.isPrimary }
                return $0.createdAt > $1.createdAt
            }
    }

    var primaryGoal: ATHLTHGoal? {
        goals.first { $0.isPrimary && $0.status == .active }
    }

    func add(_ goal: ATHLTHGoal) {
        var newGoal = goal.privateCopy
        newGoal.lastSavedAt = .now

        if goals.isEmpty && newGoal.isPlanSleepGoal != true {
            newGoal.isPrimary = true
        }

        if newGoal.isPrimary {
            goals = goals.map { existing in
                var copy = existing
                if copy.isPrimary {
                    copy.isPrimary = false
                    copy.lastSavedAt = .now
                }
                return copy
            }
        }

        goals.append(newGoal)
        normalizePrimaryGoal()
        persist()
    }

    func update(_ goal: ATHLTHGoal) {
        guard let index = goals.firstIndex(where: { $0.id == goal.id }) else { return }

        if goal.isPrimary {
            for otherIndex in goals.indices where goals[otherIndex].id != goal.id {
                if goals[otherIndex].isPrimary {
                    goals[otherIndex].isPrimary = false
                    goals[otherIndex].lastSavedAt = .now
                }
            }
        }

        var savedGoal = goal.privateCopy
        savedGoal.lastSavedAt = .now
        goals[index] = savedGoal
        normalizePrimaryGoal()
        persist()
    }

    func delete(_ goalID: UUID) {
        let wasPrimary = goals.first(where: { $0.id == goalID })?.isPrimary == true
        goals.removeAll { $0.id == goalID }

        if wasPrimary {
            normalizePrimaryGoal()
        }

        persist()
    }

    /// Import a verified private account snapshot. Local persistence stays
    /// offline-first, and account guards prevent data crossing sign-ins.
    func replaceFromAccountSync(_ incoming: [ATHLTHGoal], for userID: UUID) {
        guard accountID == userID else { return }
        let normalized = incoming.map(\.privateCopy)
        guard goals != normalized else { return }
        goals = normalized
        normalizePrimaryGoal()
        persist()
    }

    func setLinkedPlan(
        _ planID: UUID,
        goalIDs: Set<UUID>
    ) {
        var changed = false

        for index in goals.indices {
            guard goals[index].isPlanSleepGoal != true else { continue }
            if goalIDs.contains(goals[index].id) {
                if goals[index].linkedTrainingPlanID != planID {
                    goals[index].linkedTrainingPlanID = planID
                    goals[index].lastSavedAt = .now
                    changed = true
                }
            } else if goals[index].linkedTrainingPlanID == planID {
                goals[index].linkedTrainingPlanID = nil
                goals[index].lastSavedAt = .now
                changed = true
            }
        }

        if changed {
            persist()
        }
    }

    func planSleepTargetMinutes(for planID: UUID, ownerID: UUID) -> Int? {
        guard accountID == ownerID else { return nil }
        return goals.first { $0.linkedTrainingPlanID == planID && $0.isPlanSleepGoal == true }?.planSleepTargetMinutes
    }

    func setPlanSleepTarget(minutes: Int?, for planID: UUID, ownerID: UUID,
                            startDate: Date, deadline: Date?) {
        guard accountID == ownerID else { return }
        let existing = goals.first { $0.linkedTrainingPlanID == planID && $0.isPlanSleepGoal == true }
        guard let minutes else {
            if let existing { delete(existing.id) }
            return
        }
        guard (30...1440).contains(minutes), minutes.isMultiple(of: 30) else { return }
        let target = GoalTarget(metric: .sleepDurationSeconds,
                                targetValue: Double(minutes) * 60, unit: "seconds")
        if var existing {
            guard existing.target != target || existing.startDate != startDate ||
                    existing.deadline != deadline || existing.status != .active else { return }
            existing.target = target
            existing.startDate = startDate
            existing.deadline = deadline
            existing.status = .active
            existing.completedAt = nil
            update(existing)
        } else {
            add(ATHLTHGoal(
                title: ATHLTHLocalization.choose(english: "Nightly sleep goal", norwegian: "Søvnmål per natt"),
                category: .recovery, startDate: startDate, deadline: deadline,
                coverStyle: .recovery, privacy: .privateOnly, dataSource: .appleHealth,
                target: target, linkedTrainingPlanID: planID, isPlanSleepGoal: true
            ))
        }
    }

    func setPrimary(_ goalID: UUID) {
        guard goals.contains(where: { $0.id == goalID && $0.status == .active && $0.isPlanSleepGoal != true }) else { return }

        var changed = false
        for index in goals.indices {
            let shouldBePrimary = goals[index].id == goalID
            guard goals[index].isPrimary != shouldBePrimary else { continue }
            goals[index].isPrimary = shouldBePrimary
            goals[index].lastSavedAt = .now
            changed = true
        }

        if changed { persist() }
    }

    func setStatus(_ status: GoalStatus, for goalID: UUID) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }

        goals[index].status = status

        if status == .completed {
            goals[index].completedAt = goals[index].completedAt ?? Date()
        } else if status == .active || status == .paused {
            goals[index].completedAt = nil
        }

        goals[index].lastSavedAt = .now
        normalizePrimaryGoal()
        persist()
    }

    func toggleMilestone(goalID: UUID, milestoneID: UUID) {
        guard let goalIndex = goals.firstIndex(where: { $0.id == goalID }),
              let milestoneIndex = goals[goalIndex].milestones.firstIndex(where: { $0.id == milestoneID })
        else {
            return
        }

        let wasCompleted = goals[goalIndex].milestones[milestoneIndex].isCompleted

        if wasCompleted {
            goals[goalIndex].milestones[milestoneIndex].completedAt = nil
            goals[goalIndex].milestones[milestoneIndex].completionMethod = nil
            goals[goalIndex].milestones[milestoneIndex].manualOverride = .forceIncomplete

            if goals[goalIndex].status == .completed &&
                goals[goalIndex].milestones[milestoneIndex].completesGoal {
                goals[goalIndex].status = .active
                goals[goalIndex].completedAt = nil
            }
        } else {
            goals[goalIndex].milestones[milestoneIndex].completedAt = Date()
            goals[goalIndex].milestones[milestoneIndex].completionMethod = .manual
            goals[goalIndex].milestones[milestoneIndex].manualOverride = .forceCompleted

            if goals[goalIndex].milestones[milestoneIndex].completesGoal {
                goals[goalIndex].status = .completed
                goals[goalIndex].completedAt = Date()
            }
        }

        goals[goalIndex].lastSavedAt = .now
        normalizePrimaryGoal()
        persist()
    }

    func resumeAutomaticTracking(goalID: UUID, milestoneID: UUID) {
        guard let goalIndex = goals.firstIndex(where: { $0.id == goalID }),
              let milestoneIndex = goals[goalIndex].milestones.firstIndex(where: { $0.id == milestoneID })
        else {
            return
        }

        goals[goalIndex].milestones[milestoneIndex].manualOverride = .none
        goals[goalIndex].lastSavedAt = .now
        persist()
    }

    func replaceMilestones(_ milestones: [GoalMilestone], for goalID: UUID) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[index].milestones = milestones
        goals[index].lastSavedAt = .now
        persist()
    }

    func saveImageData(_ data: Data, for goalID: UUID) throws -> String {
        guard let accountID,
              let directory = Self.goalImagesDirectory?
                  .appendingPathComponent(accountID.uuidString, isDirectory: true)
        else { throw GoalStoreError.storageUnavailable }

        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        let filename = "\(goalID.uuidString).jpg"
        try data.write(to: directory.appendingPathComponent(filename), options: .atomic)
        return filename
    }

    func imageURL(for goal: ATHLTHGoal) -> URL? {
        guard let filename = goal.imageFilename,
              let accountID,
              let base = Self.goalImagesDirectory else { return nil }
        let scoped = base.appendingPathComponent(
            accountID.uuidString, isDirectory: true
        ).appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: scoped.path) { return scoped }

        // Only an account-owned goal can reach this compatibility fallback.
        // Legacy local images are copied on the next photo edit or import.
        let legacy = base.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: legacy.path) { return legacy }
        return scoped
    }

    static func removeAccountImagesAfterDeletion(_ userID: UUID) {
        guard let base = goalImagesDirectory else { return }
        let directory = base.appendingPathComponent(
            userID.uuidString, isDirectory: true
        )
        try? FileManager.default.removeItem(at: directory)
    }

    func refreshAutomaticMilestones(
        health: HealthKitManager,
        strength: StrengthWorkoutStore
    ) async {
        var changed = false

        for goalIndex in goals.indices {
            guard goals[goalIndex].status == .active else { continue }

            for milestoneIndex in goals[goalIndex].milestones.indices {
                let milestone = goals[goalIndex].milestones[milestoneIndex]

                guard !milestone.isCompleted,
                      milestone.manualOverride == .none,
                      let rule = milestone.automationRule,
                      rule.isEnabled,
                      rule.dataSource != .manual
                else {
                    continue
                }

                let evidenceStart = rule.countEvidenceOnlyAfterGoalCreation
                    ? max(goals[goalIndex].startDate, milestone.createdAt)
                    : goals[goalIndex].startDate

                let evidence: GoalAutomationEvidence?

                switch rule.dataSource {
                case .appleHealth:
                    evidence = try? await health.goalEvidence(
                        for: rule,
                        since: evidenceStart
                    )
                case .athlth:
                    evidence = strength.goalEvidence(
                        for: rule,
                        since: evidenceStart
                    )
                case .manual:
                    evidence = nil
                }

                goals[goalIndex].milestones[milestoneIndex].lastEvaluatedAt = Date()

                guard let evidence else {
                    continue
                }

                let previousDescription =
                    goals[goalIndex].milestones[milestoneIndex].lastEvidenceDescription
                goals[goalIndex].milestones[milestoneIndex].lastEvidenceDescription =
                    evidence.description

                guard Self.ruleIsSatisfied(rule, by: evidence.currentValue) else {
                    // Repeated polling is not a new edit; only persist changed results.
                    if previousDescription != evidence.description {
                        goals[goalIndex].lastSavedAt = .now
                        changed = true
                    }
                    continue
                }

                goals[goalIndex].milestones[milestoneIndex].completedAt = evidence.evidenceDate
                goals[goalIndex].lastSavedAt = .now
                goals[goalIndex].milestones[milestoneIndex].completionMethod =
                    rule.dataSource == .appleHealth ? .automaticAppleHealth : .automaticATHLTH
                changed = true

                if goals[goalIndex].milestones[milestoneIndex].completesGoal {
                    goals[goalIndex].status = .completed
                    goals[goalIndex].completedAt = evidence.evidenceDate
                }
            }
        }

        if changed {
            normalizePrimaryGoal()
            persist()
        }
    }

    private static func ruleIsSatisfied(
        _ rule: GoalAutomationRule,
        by currentValue: Double
    ) -> Bool {
        switch rule.comparison {
        case .atLeast:
            return currentValue >= rule.targetValue
        case .atMost:
            return currentValue <= rule.targetValue
        case .decreaseFromBaseline:
            guard let baseline = rule.baselineValue else { return false }
            return baseline - currentValue >= rule.targetValue
        case .increaseFromBaseline:
            guard let baseline = rule.baselineValue else { return false }
            return currentValue - baseline >= rule.targetValue
        }
    }

    private func normalizePrimaryGoal() {
        // A paused/deactivated goal is preserved but is never an active
        // primary goal. The primary badge always reflects an active goal.
        let eligibleIndices = goals.indices.filter {
            goals[$0].status == .active && goals[$0].isPlanSleepGoal != true
        }

        let primaryIndices = eligibleIndices.filter { goals[$0].isPrimary }

        if primaryIndices.count > 1 {
            let keep = primaryIndices[0]
            for index in primaryIndices where index != keep {
                goals[index].isPrimary = false
            }
        } else if primaryIndices.isEmpty, let first = eligibleIndices.first {
            goals[first].isPrimary = true
        }

        for index in goals.indices where goals[index].status != .active || goals[index].isPlanSleepGoal == true {
            goals[index].isPrimary = false
        }
    }

    private func persist() {
        guard let accountID else { return }
        AccountLocalStorage.write(goals, name: "goals", userID: accountID)
        ATHLTHTrainingDataChangeSignal.post(userID: accountID)
        NotificationCenter.default.post(
            name: Notification.Name("athlth.goalDocumentDidChange"),
            object: nil,
            userInfo: ["accountID": accountID]
        )
    }

    private static func loadGoals() -> [ATHLTHGoal] {
        guard let url = goalsURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ATHLTHGoal].self, from: data)
        else {
            return []
        }

        return decoded
    }

    private static var supportDirectory: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("ATHLTH", isDirectory: true)
    }

    private static var goalsURL: URL? {
        supportDirectory?.appendingPathComponent("goals-v1.json", isDirectory: false)
    }

    private static var goalImagesDirectory: URL? {
        supportDirectory?.appendingPathComponent("GoalImages", isDirectory: true)
    }
}

enum GoalStoreError: LocalizedError {
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .storageUnavailable:
            return ATHLTHLocalization.choose(english: "ATHLTH could not access local goal storage.", norwegian: "ATHLTH fikk ikke tilgang til de lagrede målene.")
        }
    }
}
