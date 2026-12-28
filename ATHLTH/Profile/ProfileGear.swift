import Foundation
import PhotosUI
import Supabase
import SwiftUI
import UIKit

enum ProfileGearCategory: String, CaseIterable, Identifiable, Codable {
    case watch
    case shoes
    case headphones
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watch: return ATHLTHLocalization.string( "Training watch")
        case .shoes: return ATHLTHLocalization.string( "Shoes")
        case .headphones: return ATHLTHLocalization.string( "Headphones")
        case .other: return ATHLTHLocalization.string( "Other")
        }
    }

    var shortTitle: String {
        switch self {
        case .watch: return ATHLTHLocalization.string( "Watch")
        case .shoes: return ATHLTHLocalization.string( "Shoes")
        case .headphones: return ATHLTHLocalization.string( "Headphones")
        case .other: return ATHLTHLocalization.string( "Other")
        }
    }

    var systemImage: String {
        switch self {
        case .watch: return "applewatch"
        case .shoes: return "shoeprints.fill"
        case .headphones: return "headphones"
        case .other: return "square.grid.2x2.fill"
        }
    }
}

/// Session choices are independent of the profile collection: users can
/// own multiple products, but a session uses one watch, shoe pair and headset.
enum ATHLTHWorkoutGearSelectionPolicy {
    static func isExclusive(_ category: ProfileGearCategory) -> Bool {
        category != .other
    }

    static func selecting(_ item: ProfileGearItem, in selected: Set<UUID>,
                          items: [ProfileGearItem]) -> Set<UUID> {
        var result = selected
        if isExclusive(item.category) {
            result.subtract(items.filter { $0.category == item.category }.map(\.id))
        }
        result.insert(item.id)
        return result
    }

    /// What a new workout starts with: only what the athlete has made their
    /// standard. The standard shoe follows every workout except swimming.
    static func standard(items: [ProfileGearItem], activity: WorkoutActivity,
                         runningShoeID: UUID?, isActive: (ProfileGearItem) -> Bool) -> Set<UUID> {
        var result = Set(items.filter { $0.category != .shoes && $0.isStandard == true && isActive($0) }.map(\.id))
        if activity != .swimming, let runningShoeID { result.insert(runningShoeID) }
        return result
    }

    /// Deterministic repair for older drafts with multiple items in one slot.
    /// Prefer the featured selection, then the newest item, then stable ID.
    /// Unknown IDs remain untouched until the user's gear has loaded.
    static func normalized(_ selected: Set<UUID>, items: [ProfileGearItem]) -> Set<UUID> {
        var result = selected
        for category in ProfileGearCategory.allCases where isExclusive(category) {
            let chosen = items.filter { $0.category == category && selected.contains($0.id) }
                .sorted {
                    if $0.isFeatured != $1.isFeatured { return $0.isFeatured }
                    if $0.createdAt != $1.createdAt {
                        return ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast)
                    }
                    return $0.id.uuidString < $1.id.uuidString
                }
            result.subtract(chosen.dropFirst().map(\.id))
        }
        return result
    }
}

/// One gear category in a workout, with the products to choose between.
struct ATHLTHWorkoutGearSlot: Identifiable, Equatable {
    /// The same order as the gear card on the profile.
    static let order: [ProfileGearCategory] = [.shoes, .headphones, .watch, .other]

    let category: ProfileGearCategory
    let items: [ProfileGearItem]
    let chosen: [ProfileGearItem]
    var id: String { category.rawValue }

    /// A category with nothing chosen is an empty place, never a suggestion.
    /// Shoes can be chosen for everything but swimming (only the running shoe
    /// is added by itself), and "other" only shows when there is something to
    /// choose. A retired product stays visible while
    /// this workout still uses it.
    static func slots(activity: WorkoutActivity, active: [ProfileGearItem], all: [ProfileGearItem],
                      selected: Set<UUID>) -> [ATHLTHWorkoutGearSlot] {
        let activeIDs = Set(active.map(\.id))
        let available = active + all.filter { selected.contains($0.id) && !activeIDs.contains($0.id) }
        return order.compactMap { category in
            let items = available.filter { $0.category == category }
            if items.isEmpty && (category == .other || (category == .shoes && activity == .swimming)) { return nil }
            return ATHLTHWorkoutGearSlot(
                category: category, items: items, chosen: items.filter { selected.contains($0.id) })
        }
    }
}

struct ProfileGearItem: Codable, Identifiable, Hashable {
    let id: UUID
    let userID: UUID
    let category: ProfileGearCategory
    var name: String
    var imageURL: String?
    var isFeatured: Bool
    let createdAt: Date?
    var updatedAt: Date?
    /// Chosen by the athlete as what new workouts start with. Missing in
    /// copies saved by earlier versions.
    var isStandard: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case category
        case name
        case imageURL = "image_url"
        case isFeatured = "is_featured"
        case isStandard = "is_standard"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

enum ATHLTHProfileGearVisibilityPolicy {
    static func shouldFeature(status: ProfileGearStatus, showOnProfile: Bool) -> Bool {
        status == .active && showOnProfile
    }

    static func visibleItems(_ items: [ProfileGearItem], limit: Int) -> [ProfileGearItem] {
        Array(items.filter(\.isFeatured).prefix(max(0, limit)))
    }

    /// A fixed order, so swapping gear never moves the other tiles.
    static let profileOrder: [ProfileGearCategory] = [.shoes, .headphones, .watch, .other]

    static func ordered(_ items: [ProfileGearItem]) -> [ProfileGearItem] {
        profileOrder.flatMap { category in items.filter { $0.category == category } }
    }

    /// Places to offer beside the shown gear. "Other" is only added from the list.
    static func emptyPlaces(beside items: [ProfileGearItem], limit: Int) -> [ProfileGearCategory] {
        let missing = profileOrder.filter { category in
            category != .other && !items.contains { $0.category == category }
        }
        return Array(missing.prefix(max(0, limit - items.count)))
    }
}

enum ProfileGearStatus: String, Codable, CaseIterable, Identifiable {
    case active
    case retired

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active: return ATHLTHLocalization.choose(english: "Active", norwegian: "Aktiv")
        case .retired: return ATHLTHLocalization.choose(english: "Retired", norwegian: "Ute av bruk")
        }
    }
}

enum ShoeUseType: String, Codable, CaseIterable, Identifiable {
    case daily
    case tempo
    case race
    case trail
    case treadmill
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: return ATHLTHLocalization.choose(english: "Daily", norwegian: "Daglig")
        case .tempo: return ATHLTHLocalization.choose(english: "Tempo", norwegian: "Tempo")
        case .race: return ATHLTHLocalization.choose(english: "Race", norwegian: "Konkurranse")
        case .trail: return ATHLTHLocalization.choose(english: "Trail", norwegian: "Terreng")
        case .treadmill: return ATHLTHLocalization.choose(english: "Treadmill", norwegian: "Tredemølle")
        case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        }
    }

    var icon: String {
        switch self {
        case .daily: return "sun.max.fill"
        case .tempo: return "speedometer"
        case .race: return "flag.checkered"
        case .trail: return "mountain.2.fill"
        case .treadmill: return "figure.run.treadmill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}

struct ProfileGearDetailRecord: Codable, Hashable {
    let gearID: UUID
    let userID: UUID
    var catalogItemID: UUID?
    var brand: String?
    var model: String?
    var variantLabel: String?
    var colorName: String?
    var purchasedAt: String?
    var firstUsedAt: String?
    var sizeLabel: String?
    var shoeUseType: ShoeUseType?
    var gearTypeLabel: String?
    var status: ProfileGearStatus
    var retiredAt: Date?
    var replacementTargetKM: Double?
    var isDefaultForRunning: Bool
    var notes: String?
    let createdAt: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case gearID = "gear_id"
        case userID = "user_id"
        case catalogItemID = "catalog_item_id"
        case brand
        case model
        case variantLabel = "variant_label"
        case colorName = "color_name"
        case purchasedAt = "purchased_at"
        case firstUsedAt = "first_used_at"
        case sizeLabel = "size_label"
        case shoeUseType = "shoe_use_type"
        case gearTypeLabel = "gear_type_label"
        case status
        case retiredAt = "retired_at"
        case replacementTargetKM = "replacement_target_km"
        case isDefaultForRunning = "is_default_for_running"
        case notes
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var purchasedDate: Date? {
        GearDateCodec.date(from: purchasedAt)
    }

    var firstUsedDate: Date? {
        GearDateCodec.date(from: firstUsedAt)
    }
}

struct ProfileGearDetailDraft: Hashable {
    var catalogItemID: UUID?
    var brand = ""
    var model = ""
    var variantLabel = ""
    var colorName = ""
    var purchasedAt: Date?
    var firstUsedAt: Date?
    var sizeLabel = ""
    var shoeUseType: ShoeUseType = .daily
    var gearTypeLabel = ""
    var status: ProfileGearStatus = .active
    var replacementTargetKM: Double?
    var isDefaultForRunning = false
    var notes = ""

    init(
        record: ProfileGearDetailRecord? = nil,
        category: ProfileGearCategory
    ) {
        guard let record else {
            shoeUseType = .daily
            return
        }

        catalogItemID = record.catalogItemID
        brand = record.brand ?? ""
        model = record.model ?? ""
        variantLabel = record.variantLabel ?? ""
        colorName = record.colorName ?? ""
        purchasedAt = record.purchasedDate
        firstUsedAt = record.firstUsedDate
        sizeLabel = record.sizeLabel ?? ""
        shoeUseType = record.shoeUseType ?? .daily
        gearTypeLabel = record.gearTypeLabel ?? ""
        status = record.status
        replacementTargetKM = record.replacementTargetKM
        isDefaultForRunning =
            category == .shoes && record.isDefaultForRunning
        notes = record.notes ?? ""
    }
}

private struct ProfileGearDetailWrite: Encodable {
    let gearID: UUID
    let userID: UUID
    let catalogItemID: UUID?
    let brand: String?
    let model: String?
    let variantLabel: String?
    let colorName: String?
    let purchasedAt: String?
    let firstUsedAt: String?
    let sizeLabel: String?
    let shoeUseType: ShoeUseType?
    let gearTypeLabel: String?
    let status: ProfileGearStatus
    let retiredAt: Date?
    let replacementTargetKM: Double?
    let isDefaultForRunning: Bool
    let notes: String?
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case gearID = "gear_id"
        case userID = "user_id"
        case catalogItemID = "catalog_item_id"
        case brand
        case model
        case variantLabel = "variant_label"
        case colorName = "color_name"
        case purchasedAt = "purchased_at"
        case firstUsedAt = "first_used_at"
        case sizeLabel = "size_label"
        case shoeUseType = "shoe_use_type"
        case gearTypeLabel = "gear_type_label"
        case status
        case retiredAt = "retired_at"
        case replacementTargetKM = "replacement_target_km"
        case isDefaultForRunning = "is_default_for_running"
        case notes
        case updatedAt = "updated_at"
    }
}

struct WorkoutGearUsageRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let userID: UUID
    let workoutID: UUID
    let gearID: UUID
    let workoutTitle: String
    let activityType: String
    let source: String
    let startedAt: Date
    let endedAt: Date
    let durationSeconds: Double
    let distanceMeters: Double?
    let createdAt: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case workoutID = "workout_id"
        case gearID = "gear_id"
        case workoutTitle = "workout_title"
        case activityType = "activity_type"
        case source
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case durationSeconds = "duration_seconds"
        case distanceMeters = "distance_meters"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct WorkoutGearUsageWrite: Codable, Equatable {
    let userID: UUID
    let workoutID: UUID
    let gearID: UUID
    let workoutTitle: String
    let activityType: String
    let source: String
    let startedAt: Date
    let endedAt: Date
    let durationSeconds: Double
    let distanceMeters: Double?
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case workoutID = "workout_id"
        case gearID = "gear_id"
        case workoutTitle = "workout_title"
        case activityType = "activity_type"
        case source
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case durationSeconds = "duration_seconds"
        case distanceMeters = "distance_meters"
        case updatedAt = "updated_at"
    }
}

struct ProfileGearUsageStats: Hashable {
    let workoutCount: Int
    let totalDuration: TimeInterval
    let totalDistanceMeters: Double
    let firstUsedAt: Date?
    let lastUsedAt: Date?

    static let empty = ProfileGearUsageStats(
        workoutCount: 0,
        totalDuration: 0,
        totalDistanceMeters: 0,
        firstUsedAt: nil,
        lastUsedAt: nil
    )
}

private enum GearDateCodec {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func string(from date: Date?) -> String? {
        guard let date else { return nil }
        return formatter.string(from: date)
    }

    static func date(from value: String?) -> Date? {
        guard let value else { return nil }
        return formatter.date(from: value)
    }
}

private extension String {
    var gearNilIfEmpty: String? {
        let clean = trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }
}

private struct ProfileGearInsert: Encodable {
    let id: UUID
    let userID: UUID
    let category: ProfileGearCategory
    let name: String
    let imageURL: String?
    let isFeatured: Bool
    let isStandard: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case category
        case name
        case imageURL = "image_url"
        case isFeatured = "is_featured"
        case isStandard = "is_standard"
    }
}

private struct ProfileGearUpdate: Encodable {
    let name: String
    let imageURL: String?
    let isFeatured: Bool
    let isStandard: Bool

    enum CodingKeys: String, CodingKey {
        case name
        case imageURL = "image_url"
        case isFeatured = "is_featured"
        case isStandard = "is_standard"
    }
}

// One account-scoped durable file for cached gear and unacknowledged
// workout associations. A crash between upload and acknowledgement is safe:
 // the server's existing composite unique key makes replay idempotent.
struct ProfileGearOfflineSnapshot: Codable {
    var items: [ProfileGearItem] = []
    var details: [ProfileGearDetailRecord] = []
    var usage: [WorkoutGearUsageRecord] = []
    var pending: [UUID: PendingUsage] = [:]
    // Optional for compatibility with earlier local snapshots.
    var checkpointedWorkouts: Set<UUID>? = nil

    struct PendingUsage: Codable, Equatable {
        let revision: UUID
        let writes: [WorkoutGearUsageWrite]
        var localIDs: [UUID: UUID]? = nil
    }

    static func url(_ owner: UUID) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("ProfileGearOffline", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent(owner.uuidString + ".json")
    }

    static func load(_ owner: UUID) throws -> Self {
        let file = try url(owner)
        guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
        let decoded = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        guard decoded.items.allSatisfy({ $0.userID == owner }),
              decoded.details.allSatisfy({ $0.userID == owner }),
              decoded.usage.allSatisfy({ $0.userID == owner }),
              decoded.pending.allSatisfy({ workout, entry in
                  entry.writes.allSatisfy { $0.userID == owner && $0.workoutID == workout }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return decoded
    }

    func save(_ owner: UUID) throws {
        try JSONEncoder().encode(self).write(to: Self.url(owner), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func remove(_ owner: UUID) {
        if let file = try? url(owner) { try? FileManager.default.removeItem(at: file) }
        UserDefaults.standard.removeObject(forKey: "athlth.gear.prepared-workout-ids." + owner.uuidString)
        UserDefaults.standard.removeObject(forKey: "athlth.gear.prepared-workout-date." + owner.uuidString)
    }

    func projectedUsage() -> [WorkoutGearUsageRecord] {
        var result = usage.filter { pending[$0.workoutID] == nil }
        for entry in pending.values {
            for write in entry.writes {
                let previous = usage.first { $0.workoutID == write.workoutID && $0.gearID == write.gearID }
                result.append(WorkoutGearUsageRecord(id: previous?.id ?? entry.localIDs?[write.gearID] ?? write.gearID,
                    userID: write.userID, workoutID: write.workoutID, gearID: write.gearID,
                    workoutTitle: write.workoutTitle, activityType: write.activityType, source: write.source,
                    startedAt: write.startedAt, endedAt: write.endedAt, durationSeconds: write.durationSeconds,
                    distanceMeters: write.distanceMeters, createdAt: previous?.createdAt, updatedAt: write.updatedAt))
            }
        }
        return result.sorted { $0.startedAt > $1.startedAt }
    }
}

@MainActor
final class ProfileGearStore: ObservableObject {
    @Published private(set) var items: [ProfileGearItem] = []
    @Published private(set) var detailRecords: [UUID: ProfileGearDetailRecord] = [:]
    @Published private(set) var usageRecords: [WorkoutGearUsageRecord] = []
    @Published private(set) var preparedWorkoutGearIDs: Set<UUID> = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let client: SupabaseClient
    private let defaults = UserDefaults.standard
    private var lastProfileRefreshUserID: UUID?
    private var lastProfileRefreshAt: Date?
    private var activeOfflineOwner: UUID?
    private var offlineSnapshot = ProfileGearOfflineSnapshot()
    private var offlineReadFailed = false
    private var refreshToken: UUID?
    private var hasPreparedWorkoutGearSelection = false
    private var preparedWorkoutGearAt: Date?

    private static let preparedGearIDsKey =
        "athlth.gear.prepared-workout-ids"
    private static let preparedGearDateKey =
        "athlth.gear.prepared-workout-date"
    private static let preparedGearMaxAge:
        TimeInterval = 36 * 60 * 60

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    var currentUserID: UUID? {
        guard let owner = activeOfflineOwner, client.auth.currentUser?.id == owner else { return nil }
        return owner
    }

    func switchAccount(_ owner: UUID?) {
        guard activeOfflineOwner != owner else { return }
        activeOfflineOwner = owner
        refreshToken = nil
        isLoading = false
        lastProfileRefreshUserID = nil
        lastProfileRefreshAt = nil
        errorMessage = nil
        offlineSnapshot = .init()
        offlineReadFailed = false
        preparedWorkoutGearIDs = []
        hasPreparedWorkoutGearSelection = false
        preparedWorkoutGearAt = nil
        if let owner {
            do {
                offlineSnapshot = try ProfileGearOfflineSnapshot.load(owner)
            } catch {
                offlineReadFailed = true
                errorMessage = ATHLTHLocalization.choose(english: "Saved equipment could not be read. Original data is protected.",
                    norwegian: "Lagret utstyr kunne ikke leses. Originaldata er beskyttet.")
            }
            restorePreparedWorkoutGear()
        }
        publishOfflineSnapshot()
    }

    private func publishOfflineSnapshot() {
        if items != offlineSnapshot.items { items = offlineSnapshot.items }
        let details = Dictionary(offlineSnapshot.details.map { ($0.gearID, $0) }, uniquingKeysWith: { _, latest in latest })
        if detailRecords != details { detailRecords = details }
        let usage = offlineSnapshot.projectedUsage()
        if usageRecords != usage { usageRecords = usage }
    }

    @discardableResult
    private func commitOfflineSnapshot(_ value: ProfileGearOfflineSnapshot, owner: UUID) -> Bool {
        guard activeOfflineOwner == owner, !offlineReadFailed else { return false }
        do {
            try value.save(owner)
            offlineSnapshot = value
            publishOfflineSnapshot()
            return true
        } catch {
            errorMessage = ATHLTHLocalization.choose(english: "Equipment changes could not be saved on this device.",
                norwegian: "Utstyrsendringene kunne ikke lagres på denne enheten.")
            return false
        }
    }

    private func preparedKey(_ base: String) -> String {
        base + "." + (activeOfflineOwner?.uuidString ?? "signed-out")
    }

    func items(in category: ProfileGearCategory) -> [ProfileGearItem] {
        items
            .filter { $0.category == category }
            .sorted {
                if isActive($0) != isActive($1) {
                    return isActive($0) && !isActive($1)
                }
                if $0.isFeatured != $1.isFeatured {
                    return $0.isFeatured && !$1.isFeatured
                }
                return ($0.createdAt ?? .distantPast) >
                    ($1.createdAt ?? .distantPast)
            }
    }

    func featuredItem(in category: ProfileGearCategory) -> ProfileGearItem? {
        items.first {
            $0.category == category &&
            $0.isFeatured &&
            isActive($0)
        } ?? items(in: category).first(where: isActive)
    }

    func details(for item: ProfileGearItem) -> ProfileGearDetailRecord? {
        detailRecords[item.id]
    }

    func isActive(_ item: ProfileGearItem) -> Bool {
        detailRecords[item.id]?.status != .retired
    }

    var defaultRunningShoe: ProfileGearItem? {
        items(in: .shoes).first {
            isActive($0) &&
            detailRecords[$0.id]?.isDefaultForRunning == true
        }
    }

    func activeItems(
        for activity: WorkoutActivity
    ) -> [ProfileGearItem] {
        items.filter { item in
            guard isActive(item) else { return false }

            if item.category == .shoes {
                return activity != .swimming
            }

            return true
        }
        .sorted {
            if $0.category == .shoes &&
                detailRecords[$0.id]?.isDefaultForRunning == true {
                return true
            }
            if $1.category == .shoes &&
                detailRecords[$1.id]?.isDefaultForRunning == true {
                return false
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name)
                == .orderedAscending
        }
    }

    func usage(for item: ProfileGearItem) -> [WorkoutGearUsageRecord] {
        usageRecords
            .filter { $0.gearID == item.id }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func usageStats(for item: ProfileGearItem) -> ProfileGearUsageStats {
        let rows = usage(for: item)
        guard !rows.isEmpty else { return .empty }

        return ProfileGearUsageStats(
            workoutCount: rows.count,
            totalDuration: rows.reduce(0) { $0 + $1.durationSeconds },
            // A ride does not wear a shoe, so it adds no kilometres to one.
            totalDistanceMeters: rows.reduce(0) {
                item.category == .shoes && $1.activityType == WorkoutActivity.cycling.rawValue
                    ? $0 : $0 + ($1.distanceMeters ?? 0)
            },
            firstUsedAt: rows.map(\.startedAt).min(),
            lastUsedAt: rows.map(\.startedAt).max()
        )
    }

    func gearIDs(for workoutID: UUID) -> Set<UUID> {
        Set(
            usageRecords
                .filter { $0.workoutID == workoutID }
                .map(\.gearID)
        )
    }

    func initialGearSelection(
        for activity: WorkoutActivity
    ) -> Set<UUID> {
        ATHLTHWorkoutGearSelectionPolicy.standard(
            items: items, activity: activity,
            runningShoeID: defaultRunningShoe?.id, isActive: isActive)
    }

    func isStandard(_ item: ProfileGearItem) -> Bool {
        guard isActive(item) else { return false }
        return item.category == .shoes
            ? detailRecords[item.id]?.isDefaultForRunning == true
            : item.isStandard == true
    }

    func prepareNextWorkoutGear(_ gearIDs: Set<UUID>) {
        guard activeOfflineOwner != nil else { return }
        let normalized = ATHLTHWorkoutGearSelectionPolicy.normalized(gearIDs, items: items)
        preparedWorkoutGearIDs = normalized
        hasPreparedWorkoutGearSelection = true
        preparedWorkoutGearAt = Date()

        defaults.set(
            normalized.map(\.uuidString),
            forKey: preparedKey(Self.preparedGearIDsKey)
        )
        defaults.set(
            preparedWorkoutGearAt?.timeIntervalSince1970,
            forKey: preparedKey(Self.preparedGearDateKey)
        )
    }

    func clearPreparedWorkoutGear() {
        preparedWorkoutGearIDs = []
        hasPreparedWorkoutGearSelection = false
        preparedWorkoutGearAt = nil
        defaults.removeObject(
            forKey: preparedKey(Self.preparedGearIDsKey)
        )
        defaults.removeObject(
            forKey: preparedKey(Self.preparedGearDateKey)
        )
    }

    // Completion handlers call this synchronously before any network side
    // effects. A duplicate completion cannot consume a new prepared choice
    // or replace an existing workout's gear with a default.
    func checkpointPreparedGearUsage(for workout: SocialPublishableWorkout, owner: UUID) {
        guard activeOfflineOwner == owner,
              offlineSnapshot.pending[workout.id] == nil,
              offlineSnapshot.checkpointedWorkouts?.contains(workout.id) != true,
              !usageRecords.contains(where: { $0.workoutID == workout.id }) else { return }
        let preparedIsCurrent = hasPreparedWorkoutGearSelection &&
            preparedWorkoutGearAt.map { abs(Date().timeIntervalSince($0)) <= Self.preparedGearMaxAge } == true
        let selected = preparedIsCurrent ? preparedWorkoutGearIDs :
            initialGearSelection(for: workout.activity)
        if stageGearUsage(for: workout, gearIDs: selected, checkpoint: true) {
            clearPreparedWorkoutGear()
            Task { [weak self] in
                guard let self, self.activeOfflineOwner == owner else { return }
                await self.refresh()
            }
        }
    }

    func refreshForProfile(forceRefresh: Bool = false) async {
        guard let userID = currentUserID else {
            await refresh()
            return
        }
        if !forceRefresh, offlineSnapshot.pending.isEmpty, lastProfileRefreshUserID == userID,
           let lastProfileRefreshAt,
           Date().timeIntervalSince(lastProfileRefreshAt) < 180 {
            return
        }
        guard !isLoading else { return }
        await refresh()
    }

    func refresh() async {
        guard ATHLTHNetworkAvailability.permitsNetworkAttempt,
              let userID = currentUserID, !isLoading, !offlineReadFailed else { return }
        let token = UUID()
        refreshToken = token
        isLoading = true
        defer {
            if refreshToken == token { isLoading = false; refreshToken = nil }
        }
        func current() -> Bool {
            !Task.isCancelled && currentUserID == userID && refreshToken == token
        }
        do {
            let rows: [ProfileGearItem] = try await client.from("profile_gear")
                .select().eq("user_id", value: userID).execute().value
            guard current() else { return }
            let details: [ProfileGearDetailRecord] = try await client.from("profile_gear_details")
                .select().eq("user_id", value: userID).execute().value
            guard current() else { return }
            let usage: [WorkoutGearUsageRecord] = try await client.from("workout_gear_usage")
                .select().eq("user_id", value: userID).execute().value
            guard current() else { return }
            var snapshot = offlineSnapshot
            snapshot.items = rows.filter { $0.userID == userID }
            snapshot.details = details.filter { $0.userID == userID }
            snapshot.usage = usage.filter { $0.userID == userID }
            guard commitOfflineSnapshot(snapshot, owner: userID) else { return }

            // Capture revisions, not just workout IDs. A newer edit made
            // during an upload stays in the queue for the next pass.
            let pending = offlineSnapshot.pending
            for (workoutID, entry) in pending {
                guard current() else { return }
                let ownedIDs = Set(offlineSnapshot.items.map(\.id))
                // A gear item deleted on another device must not cause
                // destructive reconciliation or repeated FK failures.
                guard entry.writes.allSatisfy({ ownedIDs.contains($0.gearID) }) else { continue }
                if !entry.writes.isEmpty {
                    try await client.from("workout_gear_usage")
                        .upsert(entry.writes, onConflict: "user_id,workout_id,gear_id").execute()
                    guard current() else { return }
                }
                let selected = Set(entry.writes.map(\.gearID))
                for record in usage where record.userID == userID && record.workoutID == workoutID && !selected.contains(record.gearID) {
                    try await client.from("workout_gear_usage").delete()
                        .eq("id", value: record.id).eq("user_id", value: userID).execute()
                    guard current() else { return }
                }
                let confirmed: [WorkoutGearUsageRecord] = try await client.from("workout_gear_usage")
                    .select().eq("user_id", value: userID).eq("workout_id", value: workoutID).execute().value
                guard current() else { return }
                guard Set(confirmed.map(\.gearID)) == selected else { continue }
                var acknowledged = offlineSnapshot
                acknowledged.usage.removeAll { $0.workoutID == workoutID }
                acknowledged.usage.append(contentsOf: confirmed.filter { $0.userID == userID && $0.workoutID == workoutID })
                if acknowledged.pending[workoutID]?.revision == entry.revision {
                    acknowledged.pending.removeValue(forKey: workoutID)
                }
                guard commitOfflineSnapshot(acknowledged, owner: userID) else { return }
            }
            lastProfileRefreshUserID = userID
            lastProfileRefreshAt = Date()
            errorMessage = nil
        } catch {
            guard current() else { return }
            // A transport failure is not a reason to erase the local catalog,
            // pending association, or workout mileage.
            if offlineSnapshot.items.isEmpty && offlineSnapshot.pending.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
    }

    func add(
        name: String,
        category: ProfileGearCategory,
        jpegData: Data?,
        showOnProfile: Bool,
        useAsStandard: Bool = false,
        detailDraft: ProfileGearDetailDraft = .init(
            category: .other
        )
    ) async -> Bool {
        guard let userID = currentUserID else {
            errorMessage = ATHLTHLocalization.choose(english: "You need to be signed in to add gear.", norwegian: "Du må være logget inn for å legge til utstyr.")
            return false
        }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            errorMessage = ATHLTHLocalization.choose(english: "Give this item a name.", norwegian: "Gi utstyret et navn.")
            return false
        }

        errorMessage = nil
        let itemID = UUID()

        do {
            let imageURL = try await uploadImageIfNeeded(
                jpegData,
                userID: userID,
                itemID: itemID
            )

            guard currentUserID == userID, !Task.isCancelled else { return false }
            let shouldFeature =
                ATHLTHProfileGearVisibilityPolicy.shouldFeature(status: detailDraft.status, showOnProfile: showOnProfile)

            if shouldFeature {
                try await clearFeatured(category)
            }

            let standard = category != .shoes && useAsStandard && detailDraft.status == .active
            if standard {
                try await clearStandard(category)
            }

            guard currentUserID == userID, !Task.isCancelled else { return false }
            let payload = ProfileGearInsert(
                id: itemID,
                userID: userID,
                category: category,
                name: cleanName,
                imageURL: imageURL?.absoluteString,
                isFeatured: shouldFeature,
                isStandard: standard
            )

            try await client
                .from("profile_gear")
                .insert(payload)
                .execute()

            guard currentUserID == userID, !Task.isCancelled else { return false }
            do {
                try await saveDetails(
                    gearID: itemID,
                    category: category,
                    draft: detailDraft
                )
            } catch {
                _ = try? await client
                    .from("profile_gear")
                    .delete()
                    .eq("id", value: itemID)
                    .eq("user_id", value: userID)
                    .execute()
                throw error
            }

            guard currentUserID == userID, !Task.isCancelled else { return false }
            await refresh()
            return currentUserID == userID
        } catch {
            guard currentUserID == userID, !Task.isCancelled else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func update(
        _ item: ProfileGearItem,
        name: String,
        jpegData: Data?,
        showOnProfile: Bool,
        useAsStandard: Bool? = nil,
        detailDraft: ProfileGearDetailDraft? = nil
    ) async -> Bool {
        guard let userID = currentUserID,
              userID == item.userID
        else {
            errorMessage = ATHLTHLocalization.choose(english: "You can only edit your own gear.", norwegian: "Du kan bare redigere ditt eget utstyr.")
            return false
        }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            errorMessage = ATHLTHLocalization.choose(english: "Give this item a name.", norwegian: "Gi utstyret et navn.")
            return false
        }

        errorMessage = nil

        do {
            let uploaded = try await uploadImageIfNeeded(
                jpegData,
                userID: userID,
                itemID: item.id
            )
            let resolvedImage = uploaded?.absoluteString ?? item.imageURL
            let status = detailDraft?.status ??
                detailRecords[item.id]?.status ??
                .active
            guard currentUserID == userID, !Task.isCancelled else { return false }
            let shouldFeature =
                ATHLTHProfileGearVisibilityPolicy.shouldFeature(status: status, showOnProfile: showOnProfile)

            if shouldFeature {
                try await clearFeatured(item.category)
            }

            let standard = item.category != .shoes && status == .active &&
                (useAsStandard ?? (item.isStandard == true))
            if standard {
                try await clearStandard(item.category)
            }

            guard currentUserID == userID, !Task.isCancelled else { return false }
            let payload = ProfileGearUpdate(
                name: cleanName,
                imageURL: resolvedImage,
                isFeatured: shouldFeature,
                isStandard: standard
            )

            try await client
                .from("profile_gear")
                .update(payload)
                .eq("id", value: item.id)
                .eq("user_id", value: userID)
                .execute()

            guard currentUserID == userID, !Task.isCancelled else { return false }
            if let detailDraft {
                try await saveDetails(
                    gearID: item.id,
                    category: item.category,
                    draft: detailDraft
                )
            }

            guard currentUserID == userID, !Task.isCancelled else { return false }
            await refresh()
            guard currentUserID == userID, !Task.isCancelled else { return false }

            return true
        } catch {
            guard currentUserID == userID, !Task.isCancelled else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func setFeatured(_ item: ProfileGearItem) async {
        guard let userID = currentUserID,
              userID == item.userID,
              isActive(item)
        else {
            return
        }

        errorMessage = nil

        do {
            try await clearFeatured(item.category)
            guard currentUserID == userID, !Task.isCancelled else { return }
            try await client
                .from("profile_gear")
                .update(["is_featured": true])
                .eq("id", value: item.id)
                .eq("user_id", value: userID)
                .execute()
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Takes the gear off the profile. The gear and its history are kept.
    func hideFromProfile(_ category: ProfileGearCategory) async {
        guard let userID = currentUserID else { return }
        errorMessage = nil
        do {
            try await clearFeatured(category)
            guard currentUserID == userID, !Task.isCancelled else { return }
            await refresh()
        } catch {
            guard currentUserID == userID else { return }
            errorMessage = error.localizedDescription
        }
    }

    func saveGearUsage(for workout: SocialPublishableWorkout, gearIDs: Set<UUID>) async -> Bool {
        guard stageGearUsage(for: workout, gearIDs: gearIDs) else { return false }
        await refresh()
        return true
    }

    private func stageGearUsage(for workout: SocialPublishableWorkout, gearIDs: Set<UUID>, checkpoint: Bool = false) -> Bool {
        guard let userID = activeOfflineOwner, !offlineReadFailed else { return false }
        let owned = items.filter { $0.userID == userID }
        let ownedIDs = Set(owned.map(\.id))
        // Never turn an unknown cached selection into a destructive clear.
        guard gearIDs.isSubset(of: ownedIDs) else { return false }
        let selected = ATHLTHWorkoutGearSelectionPolicy.normalized(gearIDs, items: owned)
        var next = offlineSnapshot
        if checkpoint {
            var marked = next.checkpointedWorkouts ?? []
            marked.insert(workout.id)
            next.checkpointedWorkouts = marked
        }
        if selected.isEmpty && offlineSnapshot.pending[workout.id] == nil &&
            !usageRecords.contains(where: { $0.workoutID == workout.id }) {
            // An unselected completion is also a durable checkpoint, but
            // must not remove a previously saved association on the server.
            return !checkpoint || commitOfflineSnapshot(next, owner: userID)
        }
        let writes = selected.sorted { $0.uuidString < $1.uuidString }.map { gearID in
            WorkoutGearUsageWrite(userID: userID, workoutID: workout.id, gearID: gearID,
                workoutTitle: String(workout.title.prefix(160)), activityType: workout.activity.rawValue,
                source: String(workout.source.prefix(80)), startedAt: workout.startDate, endedAt: workout.endDate,
                durationSeconds: max(workout.duration, 0), distanceMeters: workout.distanceMeters.map { max($0, 0) },
                updatedAt: Date())
        }
        let previous = next.pending[workout.id]?.localIDs ?? [:]
        let ids = Dictionary(uniqueKeysWithValues: selected.map { ($0, previous[$0] ?? UUID()) })
        next.pending[workout.id] = .init(revision: UUID(), writes: writes, localIDs: ids)
        return commitOfflineSnapshot(next, owner: userID)
    }

    func delete(_ item: ProfileGearItem) async {
        guard let userID = currentUserID,
              userID == item.userID
        else {
            return
        }

        errorMessage = nil

        do {
            try await client
                .from("profile_gear")
                .delete()
                .eq("id", value: item.id)
                .eq("user_id", value: userID)
                .execute()

            if item.imageURL != nil {
                let path = imagePath(userID: userID, itemID: item.id)
                _ = try? await client.storage
                    .from("profile-gear")
                    .remove(paths: [path])
            }

            await refresh()

            if !items.contains(where: {
                $0.category == item.category && $0.isFeatured
            }),
            let replacement = items(in: item.category).first(
                where: isActive
            ) {
                await setFeatured(replacement)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restorePreparedWorkoutGear() {
        let rawIDs =
            defaults.stringArray(
                forKey: preparedKey(Self.preparedGearIDsKey)
            ) ?? []
        let timestamp =
            defaults.double(
                forKey: preparedKey(Self.preparedGearDateKey)
            )

        guard timestamp > 0 else {
            return
        }

        let date = Date(
            timeIntervalSince1970: timestamp
        )
        guard abs(Date().timeIntervalSince(date)) <=
                Self.preparedGearMaxAge
        else {
            defaults.removeObject(
                forKey: preparedKey(Self.preparedGearIDsKey)
            )
            defaults.removeObject(
                forKey: preparedKey(Self.preparedGearDateKey)
            )
            return
        }

        preparedWorkoutGearIDs = Set(
            rawIDs.compactMap(UUID.init(uuidString:))
        )
        preparedWorkoutGearAt = date
        hasPreparedWorkoutGearSelection = true
    }

    private func saveDetails(
        gearID: UUID,
        category: ProfileGearCategory,
        draft: ProfileGearDetailDraft
    ) async throws {
        guard let userID = currentUserID else {
            throw ProfileGearError.notAuthenticated
        }

        let isActiveStatus = draft.status == .active
        let shouldDefault =
            category == .shoes &&
            isActiveStatus &&
            draft.isDefaultForRunning

        if shouldDefault {
            try await client
                .from("profile_gear_details")
                .update(["is_default_for_running": false])
                .eq("user_id", value: userID)
                .execute()
        }

        let payload = ProfileGearDetailWrite(
            gearID: gearID,
            userID: userID,
            catalogItemID: draft.catalogItemID,
            brand: draft.brand.gearNilIfEmpty,
            model: draft.model.gearNilIfEmpty,
            variantLabel: draft.variantLabel.gearNilIfEmpty,
            colorName: draft.colorName.gearNilIfEmpty,
            purchasedAt: GearDateCodec.string(from: draft.purchasedAt),
            firstUsedAt: GearDateCodec.string(from: draft.firstUsedAt),
            sizeLabel:
                category == .shoes
                    ? draft.sizeLabel.gearNilIfEmpty
                    : nil,
            shoeUseType:
                category == .shoes
                    ? draft.shoeUseType
                    : nil,
            gearTypeLabel:
                category == .other
                    ? draft.gearTypeLabel.gearNilIfEmpty
                    : nil,
            status: draft.status,
            retiredAt:
                draft.status == .retired
                    ? detailRecords[gearID]?.retiredAt ?? Date()
                    : nil,
            replacementTargetKM:
                category == .shoes
                    ? draft.replacementTargetKM
                    : nil,
            isDefaultForRunning: shouldDefault,
            notes: draft.notes.gearNilIfEmpty,
            updatedAt: Date()
        )

        try await client
            .from("profile_gear_details")
            .upsert(payload)
            .execute()
    }

    private func clearFeatured(
        _ category: ProfileGearCategory
    ) async throws {
        guard let userID = currentUserID else { return }

        try await client
            .from("profile_gear")
            .update(["is_featured": false])
            .eq("user_id", value: userID)
            .eq("category", value: category.rawValue)
            .execute()
    }

    private func clearStandard(
        _ category: ProfileGearCategory
    ) async throws {
        guard let userID = currentUserID else { return }

        try await client
            .from("profile_gear")
            .update(["is_standard": false])
            .eq("user_id", value: userID)
            .eq("category", value: category.rawValue)
            .execute()
    }

    private func uploadImageIfNeeded(
        _ jpegData: Data?,
        userID: UUID,
        itemID: UUID
    ) async throws -> URL? {
        guard let jpegData else { return nil }

        guard jpegData.count <= 5_242_880 else {
            throw ProfileGearError.imageTooLarge
        }

        let published =
            try await ATHLTHPublicImagePublisher
                .publish(
                    jpegData: jpegData,
                    purpose:
                        .profileGear,
                    entityID:
                        itemID,
                    client: client
                )

        return published.url
    }

    private func imagePath(
        userID: UUID,
        itemID: UUID
    ) -> String {
        "\(userID.uuidString.lowercased())/\(itemID.uuidString.lowercased()).jpg"
    }
}

enum ProfileGearError: LocalizedError {
    case imageTooLarge
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .imageTooLarge:
            return ATHLTHLocalization.string( "Gear photos must be smaller than 5 MB.")
        case .notAuthenticated:
            return ATHLTHLocalization.string( "You need to be signed in to update gear.")
        }
    }
}

struct ProfileGearManagerView: View {
    @EnvironmentObject private var gear: ProfileGearStore

    @State private var addingCategory: ProfileGearCategory?

    var body: some View {
        List {
            Section {
                summaryCard
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            ForEach(ProfileGearCategory.allCases) { category in
                Section {
                    let categoryItems = gear.items(in: category)

                    if categoryItems.isEmpty {
                        Button {
                            addingCategory = category
                        } label: {
                            addGearRow(
                                title: ATHLTHLocalization.format(
                                    english: "Add %@",
                                    norwegian: "Legg til %@",
                                    category.shortTitle.lowercased()
                                ),
                                category: category
                            )
                        }
                    } else {
                        ForEach(categoryItems) { item in
                            NavigationLink {
                                ProfileGearDetailView(item: item)
                            } label: {
                                gearRow(item)
                            }
                        }
                        .onDelete { offsets in
                            let rows = categoryItems
                            for index in offsets {
                                guard rows.indices.contains(index)
                                else { continue }

                                Task {
                                    await gear.delete(rows[index])
                                }
                            }
                        }

                        Button {
                            addingCategory = category
                        } label: {
                            addGearRow(
                                title: ATHLTHLocalization.choose(
                                    english: "Add another",
                                    norwegian: "Legg til en til"
                                ),
                                category: category
                            )
                        }
                    }
                } header: {
                    HStack(spacing: 10) {
                        ProfileGearCategoryIcon(
                            category: category,
                            size: 16,
                            color: ATHLTHGearStage.midnight
                        )
                        .frame(width: 32, height: 32)
                        .background(Color.white, in: Circle())
                        .overlay {
                            Circle().strokeBorder(ATHLTHGearStage.gold.opacity(0.55), lineWidth: 0.8)
                        }
                        .accessibilityHidden(true)

                        Text(category.title)
                            .font(.system(.headline, design: .serif))
                            .foregroundStyle(ATHLTHTheme.primaryText)

                        Spacer(minLength: 8)

                        let count = gear.items(in: category).count
                        if count > 0 {
                            Text("\(count)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .accessibilityLabel(ATHLTHLocalization.choose(
                                    english: "\(count) saved",
                                    norwegian: "\(count) lagret"
                                ))
                        }
                    }
                    .textCase(nil)
                    .padding(.bottom, 6)
                }
                .listRowBackground(Color.white)
            }

            Section {
                NavigationLink {
                    AthleteGearMaintenanceView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "wrench.adjustable")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 38, height: 38)
                            .background(
                                ATHLTHTheme.accentSoft,
                                in: RoundedRectangle(cornerRadius: 12)
                            )

                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Gear maintenance",
                                norwegian: "Vedlikehold av utstyr"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)

                            Text(ATHLTHLocalization.choose(
                                english: "Service intervals and reminders",
                                norwegian: "Serviceintervaller og påminnelser"
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            } header: {
                Text(ATHLTHLocalization.choose(
                    english: "Maintenance",
                    norwegian: "Vedlikehold"
                ))
            }
            .listRowBackground(Color.white)

            if let error = gear.errorMessage {
                Section {
                    Label(
                        error,
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .scrollContentBackground(.hidden)
        .background(
            ATHLTHPremiumCanvas(
                accent: ATHLTHTheme.accentDeep.opacity(0.18)
            )
        )
        .tint(ATHLTHTheme.accentDeep)
        .navigationTitle(ATHLTHLocalization.choose(english: "My gear", norwegian: "Mitt utstyr"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await gear.refresh()
        }
        .refreshable {
            await gear.refresh()
        }
        .sheet(item: $addingCategory) { category in
            NavigationStack {
                ProfileGearEditorView(category: category)
            }
            .environmentObject(gear)
        }
    }

    private var summaryCard: some View {
        let featured = ProfileGearCategory.allCases.compactMap { gear.featuredItem(in: $0) }.count
        let saved = gear.items.count

        return VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "YOUR KIT", norwegian: "UTSTYRET DITT"))
                .font(.caption2.weight(.semibold))
                .tracking(1.6)
                .foregroundStyle(ATHLTHGearStage.gold)
            Text(ATHLTHLocalization.choose(
                english: "\(featured) on your profile",
                norwegian: "\(featured) på profilen"
            ))
            .font(.system(.title2, design: .serif, weight: .semibold))
            .foregroundStyle(.white)
            Text(ATHLTHLocalization.choose(
                english: "\(saved) item\(saved == 1 ? "" : "s") saved",
                norwegian: "\(saved) ting lagret"
            ))
            .font(.footnote)
            .foregroundStyle(Color.white.opacity(0.72))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: [ATHLTHGearStage.midnight, ATHLTHGearStage.midnight.opacity(0.86)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(ATHLTHGearStage.gold.opacity(0.35), lineWidth: 0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private func addGearRow(
        title: String,
        category: ProfileGearCategory
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ATHLTHGearStage.midnight)
                .frame(width: 68, height: 40)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            ATHLTHGearStage.gold.opacity(0.7),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                        )
                }
                .accessibilityHidden(true)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)

            Spacer()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func gearRow(
        _ item: ProfileGearItem
    ) -> some View {
        let details = gear.details(for: item)
        let stats = gear.usageStats(for: item)

        return HStack(spacing: 14) {
            ProfileGearThumb(
                item: item,
                brand: details?.brand,
                model: details?.model,
                color: details?.colorName,
                size: 68
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.system(.callout, design: .serif, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(2)

                Text(
                    rowSubtitle(
                        item,
                        details: details,
                        stats: stats
                    )
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)

                HStack(spacing: 6) {
                    if item.isFeatured {
                        badge(
                            ATHLTHLocalization.choose(english: "ON PROFILE", norwegian: "PÅ PROFILEN"),
                            icon: "star.fill",
                            fill: ATHLTHGearStage.gold.opacity(0.22)
                        )
                    }
                    if details?.status == .retired {
                        badge(
                            ATHLTHLocalization.choose(english: "RETIRED", norwegian: "UTGÅTT"),
                            fill: Color.black.opacity(0.06)
                        )
                    } else if gear.isStandard(item) {
                        badge("STANDARD", fill: ATHLTHGearStage.midnight.opacity(0.09))
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private func badge(_ title: String, icon: String? = nil, fill: Color) -> some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .accessibilityHidden(true)
            }
            Text(title)
        }
        .font(.system(.caption2, weight: .bold))
        .foregroundStyle(ATHLTHGearStage.midnight)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(fill, in: Capsule())
    }

    private func rowSubtitle(
        _ item: ProfileGearItem,
        details: ProfileGearDetailRecord?,
        stats: ProfileGearUsageStats
    ) -> String {
        var parts: [String] = []

        if let brand = details?.brand {
            parts.append(brand)
        }

        if item.category == .shoes {
            if let use = details?.shoeUseType {
                parts.append(use.title)
            }

            if stats.totalDistanceMeters > 0 {
                parts.append(
                    String(
                        format: "%.0f km",
                        stats.totalDistanceMeters / 1_000
                    )
                )
            }
        } else if stats.workoutCount > 0 {
            parts.append(
                ATHLTHLocalization.choose(
                    english: "\(stats.workoutCount) workout\(stats.workoutCount == 1 ? "" : "s")",
                    norwegian: "\(stats.workoutCount) økt\(stats.workoutCount == 1 ? "" : "er")")
            )
        }

        if parts.isEmpty {
            parts.append(
                item.isFeatured
                    ? ATHLTHLocalization.choose(english: "Shown on profile", norwegian: "Vises på profilen")
                    : ATHLTHLocalization.choose(english: "Saved gear", norwegian: "Lagret utstyr")
            )
        }

        return parts.joined(separator: " · ")
    }
}

struct ProfileGearThumb: View {
    let item: ProfileGearItem
    var brand: String? = nil
    var model: String? = nil
    var color: String? = nil
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: size * 0.22,
                style: .continuous
            )
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.88),
                        ATHLTHGearGhostStyle.tint(
                            for: item.category
                        ).opacity(0.12)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            if let value = item.imageURL,
               let url = URL(string: value) {
                ATHLTHStorageImage(url: url, maxPixelSize: 192) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(5)
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }

    private var fallback: some View {
        ProfileGearCatalogThumbnail(
            category: item.category,
            brand: brand ?? "",
            model: model ?? item.name,
            color: color ?? "",
            size: 45
        )
    }
}

private enum ProfileGearCatalogPicker: String, Identifiable {
    case brand
    case model

    var id: String { rawValue }
}

private struct ProfileGearColorChoice: Identifiable {
    let english: String
    let norwegian: String

    var id: String { english }

    var title: String {
        ATHLTHLocalization.choose(
            english: english,
            norwegian: norwegian
        )
    }

    func matches(_ value: String) -> Bool {
        english.compare(
            value,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) == .orderedSame ||
        norwegian.compare(
            value,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) == .orderedSame
    }
}

struct ProfileGearEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var gear: ProfileGearStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    @StateObject private var catalog = GearCatalogStore()

    let category: ProfileGearCategory
    let existing: ProfileGearItem?

    @State private var name: String
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var showOnProfile: Bool
    @State private var detailDraft: ProfileGearDetailDraft
    @State private var hasPurchasedDate = false
    @State private var hasFirstUsedDate = false
    @State private var replacementTargetText = ""
    @State private var saving = false
    @State private var localError: String?
    @State private var didLoadDetails = false
    @State private var useAsStandard: Bool
    @State private var manualBrand = false
    @State private var manualModel = false
    @State private var manualColor = false
    @State private var lastAutoName: String?
    @State private var catalogPicker: ProfileGearCatalogPicker?
    @State private var catalogSearchText = ""

    private static let colorChoices: [ProfileGearColorChoice] = [
        .init(english: "Black", norwegian: "Svart"),
        .init(english: "White", norwegian: "Hvit"),
        .init(english: "Gray", norwegian: "Grå"),
        .init(english: "Silver", norwegian: "Sølv"),
        .init(english: "Midnight", norwegian: "Midnatt"),
        .init(english: "Starlight", norwegian: "Stjerneskinn"),
        .init(english: "Blue", norwegian: "Blå"),
        .init(english: "Navy", norwegian: "Mørkeblå"),
        .init(english: "Red", norwegian: "Rød"),
        .init(english: "Green", norwegian: "Grønn"),
        .init(english: "Pink", norwegian: "Rosa"),
        .init(english: "Purple", norwegian: "Lilla"),
        .init(english: "Beige", norwegian: "Beige"),
        .init(english: "Brown", norwegian: "Brun"),
        .init(english: "Gold", norwegian: "Gull"),
        .init(english: "Orange", norwegian: "Oransje"),
        .init(english: "Yellow", norwegian: "Gul"),
        .init(english: "Transparent", norwegian: "Gjennomsiktig")
    ]

    private var selectedColorTitle: String {
        guard !detailDraft.colorName.isEmpty else {
            return ATHLTHLocalization.choose(
                english: "Choose",
                norwegian: "Velg"
            )
        }
        let first = colorParts.first ?? detailDraft.colorName
        return Self.colorChoices.first {
            $0.matches(first)
        }?.title ?? first
    }

    init(
        category: ProfileGearCategory,
        existing: ProfileGearItem? = nil
    ) {
        self.category = category
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _showOnProfile = State(
            initialValue: existing?.isFeatured ?? true
        )
        _detailDraft = State(
            initialValue: ProfileGearDetailDraft(
                category: category
            )
        )
        _useAsStandard = State(initialValue: existing?.isStandard == true)
    }

    var body: some View {
        let photoButtonTitle =
            imageData == nil
                ? ATHLTHLocalization.choose(english: "Choose photo", norwegian: "Velg bilde")
                : ATHLTHLocalization.choose(english: "Change photo", norwegian: "Bytt bilde")

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heroCard(photoButtonTitle: photoButtonTitle)
                productCard
                choicesCard
                if category == .shoes {
                    shoeCard
                }
                historyCard
                if let existing {
                    usageCard(existing)
                }
                notesCard

                if let displayedError =
                    localError ?? gear.errorMessage {
                    Label(
                        displayedError,
                        systemImage:
                            "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: ATHLTHPlanDesign.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(
            ATHLTHPremiumCanvas(
                accent: ATHLTHGearGhostStyle.tint(
                    for: category
                ).opacity(0.22)
            )
        )
        .tint(ATHLTHTheme.accentDeep)
        .navigationTitle(
            existing == nil
                ? ATHLTHLocalization.choose(english: "Add \(category.shortTitle.lowercased())", norwegian: "Legg til \(category.shortTitle.lowercased())")
                : ATHLTHLocalization.choose(english: "Edit \(category.shortTitle.lowercased())", norwegian: "Rediger \(category.shortTitle.lowercased())")
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                    dismiss()
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                    Task { await save() }
                }
                .disabled(
                    name.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty ||
                    saving
                )
            }
        }
        .sheet(item: $catalogPicker) { picker in
            catalogChoiceSheet(for: picker)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: detailDraft.status) { _, status in
            if status == .retired {
                detailDraft.isDefaultForRunning = false
                useAsStandard = false
                showOnProfile = false
            }
        }
        .onChange(of: selectedPhoto) { _, newValue in
            guard let newValue else { return }

            Task {
                do {
                    guard
                        let raw = try await newValue
                            .loadTransferable(type: Data.self),
                        let image = UIImage(data: raw),
                        let jpeg = image.jpegData(
                            compressionQuality: 0.82
                        )
                    else {
                        throw ProfileGearError.imageTooLarge
                    }

                    imageData = jpeg
                } catch {
                    localError = error.localizedDescription
                }
            }
        }
        .task {
            guard !didLoadDetails else { return }
            didLoadDetails = true

            if category == .watch {
                watchConnection.refreshStatus()
            }

            if gear.items.isEmpty {
                await gear.refresh()
            }

            await catalog.refresh(category: category)

            if let existing, let current = gear.items.first(where: { $0.id == existing.id }) {
                useAsStandard = current.isStandard == true
            }

            if let existing,
               let record = gear.details(for: existing) {
                detailDraft = ProfileGearDetailDraft(
                    record: record,
                    category: category
                )
                hasPurchasedDate =
                    detailDraft.purchasedAt != nil
                hasFirstUsedDate =
                    detailDraft.firstUsedAt != nil

                if let target =
                    detailDraft.replacementTargetKM {
                    replacementTargetText =
                        String(format: "%.0f", target)
                }

                reconcileCatalogSelection()
                // Typed text, unless every colour in it is one of the choices.
                manualColor = !colorParts.allSatisfy { part in
                    Self.colorChoices.contains { $0.matches(part) }
                }
            }
        }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func editorCard<Content: View>(
        _ title: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title)
                    .font(.athlthProfileCardTitle)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
    }

    private func fieldRow<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 8)
            content()
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
        }
        .frame(minHeight: 48)
    }

    private func textRow(_ label: String, text: Binding<String>, prompt: String? = nil) -> some View {
        fieldRow(label) {
            TextField(prompt ?? tr("Optional", "Valgfritt"), text: text)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(label)
        }
    }

    private func toggleRow(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .frame(minHeight: 56)
        .disabled(detailDraft.status == .retired)
    }

    private var productLine: String {
        [detailDraft.brand, detailDraft.variantLabel,
         detailDraft.colorName.isEmpty ? "" : selectedColorTitle]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// The product on a dark stage, with its name below.
    private func heroCard(photoButtonTitle: String) -> some View {
        VStack(spacing: 8) {
            preview
                .frame(height: 168)
            TextField(
                "",
                text: $name,
                prompt: Text(category == .shoes
                    ? tr("Name, e.g. Pegasus 42", "Navn, for eksempel Pegasus 42")
                    : tr("Name", "Navn"))
                    .foregroundColor(.white.opacity(0.45))
            )
            .font(.athlthProfileCardTitle)
            .foregroundStyle(.white)
            .tint(ATHLTHGearStage.gold)
            .multilineTextAlignment(.center)
            .accessibilityLabel(tr("Name", "Navn"))
            Capsule()
                .fill(ATHLTHGearStage.gold)
                .frame(width: 28, height: 2)
            if !productLine.isEmpty {
                Text(productLine.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(1.4)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.62))
            }
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(photoButtonTitle, systemImage: "camera")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(.white.opacity(0.10), in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.7) }
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background(
            RadialGradient(
                colors: [ATHLTHGearStage.spotlight, ATHLTHGearStage.midnight],
                center: UnitPoint(x: 0.5, y: 0.26),
                startRadius: 4,
                endRadius: 250
            ),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [ATHLTHGearStage.gold.opacity(0.55), .white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        }
        .shadow(color: ATHLTHGearStage.midnight.opacity(0.22), radius: 18, y: 10)
    }

    private var choicesCard: some View {
        editorCard(tr("In ATHLTH", "I ATHLTH")) {
            if category == .shoes {
                toggleRow(
                    tr("Standard shoe", "Standardsko"),
                    tr("Chosen in new workouts", "Velges i nye økter"),
                    isOn: $detailDraft.isDefaultForRunning)
                    .accessibilityIdentifier("athlth-gear-standard")
            } else {
                toggleRow(
                    tr("Use as standard", "Bruk som standard"),
                    tr("Chosen in new workouts", "Velges i nye økter"),
                    isOn: $useAsStandard)
                    .accessibilityIdentifier("athlth-gear-standard")
            }
            Divider()
            toggleRow(
                tr("Show on profile", "Vis på profilen"),
                tr("One of each kind", "Ett utstyr av hver type"),
                isOn: $showOnProfile)
            Divider()
            fieldRow("Status") {
                Picker("Status", selection: $detailDraft.status) {
                    ForEach(ProfileGearStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            if detailDraft.status == .retired {
                Text(tr("Stays in your history, but is not offered in new workouts.",
                        "Blir i historikken, men tilbys ikke i nye økter."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.bottom, 8)
            }
        }
    }

    private var shoeCard: some View {
        editorCard(tr("Shoe", "Sko")) {
            textRow(tr("Size", "Størrelse"), text: $detailDraft.sizeLabel)
            Divider()
            fieldRow(tr("Used for", "Brukes til")) {
                Picker(tr("Used for", "Brukes til"), selection: $detailDraft.shoeUseType) {
                    ForEach(ShoeUseType.allCases) { type in
                        Label(type.title, systemImage: type.icon).tag(type)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            Divider()
            textRow(tr("Replace after (km)", "Bytt etter (km)"), text: $replacementTargetText)
                .keyboardType(.decimalPad)
        }
    }

    private var historyCard: some View {
        editorCard(tr("Dates", "Datoer")) {
            dateRow(tr("Purchased", "Kjøpt"), isSet: $hasPurchasedDate, date: $detailDraft.purchasedAt)
            Divider()
            dateRow(tr("First used", "Først brukt"), isSet: $hasFirstUsedDate, date: $detailDraft.firstUsedAt)
        }
    }

    private func dateRow(_ label: String, isSet: Binding<Bool>, date: Binding<Date?>) -> some View {
        fieldRow(label) {
            if isSet.wrappedValue {
                DatePicker(
                    label,
                    selection: Binding(
                        get: { date.wrappedValue ?? Date() },
                        set: { date.wrappedValue = $0 }),
                    in: ...Date(),
                    displayedComponents: .date
                )
                .labelsHidden()
                Button {
                    isSet.wrappedValue = false
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(minWidth: 32, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Remove date", "Fjern dato") + " " + label)
            } else {
                Button(tr("Add", "Legg til")) {
                    isSet.wrappedValue = true
                }
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(minHeight: 44)
                .accessibilityLabel(tr("Add date", "Legg til dato") + " " + label)
            }
        }
    }

    private var notesCard: some View {
        editorCard(tr("Notes", "Notater")) {
            TextField(tr("Optional", "Valgfritt"), text: $detailDraft.notes, axis: .vertical)
                .font(.subheadline)
                .lineLimit(2...5)
                .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func usageCard(_ item: ProfileGearItem) -> some View {
        let stats = gear.usageStats(for: item)
        if stats.workoutCount > 0 {
            editorCard(tr("Used so far", "Brukt så langt")) {
                HStack(alignment: .top, spacing: 8) {
                    usageValue("\(stats.workoutCount)", tr("Workouts", "Økter"))
                    usageValue(compactDuration(stats.totalDuration), tr("Time", "Tid"))
                    if category == .shoes {
                        usageValue(String(format: "%.0f km", stats.totalDistanceMeters / 1_000),
                                   tr("Distance", "Distanse"))
                    }
                    if let lastUsed = stats.lastUsedAt {
                        usageValue(lastUsed.formatted(.dateTime.day().month(.abbreviated)),
                                   tr("Last used", "Sist brukt"))
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func usageValue(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(label)
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var catalogBrands: [String] {
        catalog.brands(for: category)
    }

    private var visibleCatalogBrands: [String] {
        guard !catalogSearchText.isEmpty else { return catalogBrands }
        return catalogBrands.filter {
            $0.localizedStandardContains(catalogSearchText)
        }
    }

    private var visibleCatalogModels: [GearCatalogEntry] {
        guard !catalogSearchText.isEmpty else { return catalogModels }
        return catalogModels.filter {
            $0.model.localizedStandardContains(catalogSearchText) ||
            $0.brand.localizedStandardContains(catalogSearchText)
        }
    }

    private func openCatalogPicker(_ picker: ProfileGearCatalogPicker) {
        catalogSearchText = ""
        catalogPicker = picker
    }

    private func catalogChoiceSheet(
        for picker: ProfileGearCatalogPicker
    ) -> some View {
        NavigationStack {
            List {
                if picker == .brand {
                    ForEach(visibleCatalogBrands, id: \.self) { brand in
                        Button {
                            selectCatalogBrand(brand)
                            catalogPicker = nil
                        } label: {
                            HStack(spacing: 11) {
                                ProfileGearCatalogThumbnail(
                                    category: category,
                                    brand: brand,
                                    model: catalog.models(
                                        for: category,
                                        brand: brand
                                    ).first?.model ?? "",
                                    size: 36
                                )
                                Text(brand)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ATHLTHTheme.primaryText)
                                Spacer(minLength: 8)
                                if detailDraft.brand == brand {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                }
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    ForEach(visibleCatalogModels) { item in
                        Button {
                            selectCatalogEntry(item)
                            catalogPicker = nil
                        } label: {
                            HStack(spacing: 11) {
                                ProfileGearCatalogThumbnail(
                                    category: category,
                                    brand: item.brand,
                                    model: item.model,
                                    size: 36
                                )
                                Text(item.model)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ATHLTHTheme.primaryText)
                                    .lineLimit(2)
                                Spacer(minLength: 8)
                                if detailDraft.model == item.model {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(ATHLTHTheme.accentDeep)
                                }
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section {
                    Button {
                        detailDraft.catalogItemID = nil
                        if picker == .brand {
                            detailDraft.brand = ""
                            detailDraft.model = ""
                            manualBrand = true
                            manualModel = true
                        } else {
                            detailDraft.model = ""
                            manualModel = true
                        }
                        detailDraft.variantLabel = ""
                        catalogPicker = nil
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Enter manually",
                                norwegian: "Skriv inn manuelt"
                            ),
                            systemImage: "square.and.pencil"
                        )
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ATHLTHTheme.canvasBottom)
            .searchable(
                text: $catalogSearchText,
                prompt: ATHLTHLocalization.choose(
                    english: "Search equipment",
                    norwegian: "Søk etter utstyr"
                )
            )
            .navigationTitle(
                picker == .brand
                    ? ATHLTHLocalization.choose(english: "Choose brand", norwegian: "Velg merke")
                    : ATHLTHLocalization.choose(english: "Choose model", norwegian: "Velg modell")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                        catalogPicker = nil
                    }
                }
            }
        }
        .tint(ATHLTHTheme.accentDeep)
    }

    private var catalogModels: [GearCatalogEntry] {
        guard !detailDraft.brand.isEmpty else { return [] }
        return catalog.models(
            for: category,
            brand: detailDraft.brand
        )
    }

    private var suggestedModels: [GearCatalogEntry] {
        guard !detailDraft.brand.isEmpty else {
            return catalog.featured(
                for: category,
                limit: 6
            )
        }

        return catalog.featured(
            for: category,
            brand: detailDraft.brand,
            limit: 6
        )
    }

    private var selectedCatalogEntry: GearCatalogEntry? {
        if let item = catalog.entry(id: detailDraft.catalogItemID) {
            return item
        }

        return catalog.matchingEntry(
            category: category,
            brand: detailDraft.brand,
            model: detailDraft.model
        )
    }

    private var productCard: some View {
        editorCard(tr("Product", "Produkt")) {
            if category == .watch,
               watchConnection.paired == true,
               detailDraft.brand != "Apple" {
                Button {
                    selectCatalogBrand("Apple")
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "applewatch")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(tr("Your Apple Watch was found", "Apple Watch funnet"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Spacer(minLength: 8)
                        Text(tr("Use", "Bruk"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }

            if category == .other {
                textRow(tr("Type", "Type"), text: $detailDraft.gearTypeLabel,
                        prompt: tr("e.g. chest strap", "f.eks. pulsbelte"))
                Divider()
                textRow(tr("Brand", "Merke"), text: $detailDraft.brand)
                Divider()
                textRow(tr("Model", "Modell"), text: $detailDraft.model)
                Divider()
                textRow(tr("Variant", "Variant"), text: $detailDraft.variantLabel)
                Divider()
            } else {
                brandRows
                modelRows
                variantRows
            }

            colorRows

            if catalog.isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(tr("Loading products…", "Laster produkter…"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .padding(.bottom, 8)
            } else if let error = catalog.errorMessage {
                Label(
                    tr("The product list is unavailable. You can still type it in.",
                       "Produktlisten er ikke tilgjengelig. Du kan skrive inn selv."),
                    systemImage: "wifi.exclamationmark"
                )
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHint(error)
                .padding(.bottom, 8)
            }
        }
    }

    private func pickerValue(_ value: String, model: String?) -> some View {
        HStack(spacing: 7) {
            if let model, !value.isEmpty {
                ProfileGearCatalogThumbnail(
                    category: category, brand: detailDraft.brand, model: model,
                    color: detailDraft.colorName, size: 27)
            }
            Text(value.isEmpty ? tr("Choose", "Velg") : value)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(minHeight: 32)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private var brandRows: some View {
        if manualBrand || catalogBrands.isEmpty {
            textRow(tr("Brand", "Merke"), text: $detailDraft.brand)
            if !catalogBrands.isEmpty {
                linkButton(tr("Choose from the list", "Velg fra listen")) {
                    manualBrand = false
                    manualModel = false
                }
            }
        } else {
            fieldRow(tr("Brand", "Merke")) {
                Button {
                    openCatalogPicker(.brand)
                } label: {
                    pickerValue(detailDraft.brand, model: detailDraft.model)
                }
                .buttonStyle(.plain)
            }
        }
        Divider()
    }

    @ViewBuilder
    private var modelRows: some View {
        if !detailDraft.brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if manualModel || catalogModels.isEmpty {
                textRow(tr("Model", "Modell"), text: $detailDraft.model)
                    .onChange(of: detailDraft.model) { _, _ in
                        detailDraft.catalogItemID = nil
                        detailDraft.variantLabel = ""
                    }
                if !catalogModels.isEmpty {
                    linkButton(tr("Choose from the list", "Velg fra listen")) {
                        manualModel = false
                    }
                }
            } else {
                fieldRow(tr("Model", "Modell")) {
                    Button {
                        openCatalogPicker(.model)
                    } label: {
                        pickerValue(detailDraft.model, model: detailDraft.model)
                    }
                    .buttonStyle(.plain)
                }
            }
            if !suggestedModels.isEmpty && detailDraft.model.isEmpty && !manualModel {
                suggestedRow
            }
            Divider()
        }
    }

    private var suggestedRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestedModels) { item in
                    Button {
                        selectCatalogEntry(item)
                    } label: {
                        HStack(spacing: 6) {
                            ProfileGearCatalogThumbnail(
                                category: category, brand: item.brand, model: item.model, size: 28)
                            Text(item.model)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 40)
                        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var variantRows: some View {
        if let entry = selectedCatalogEntry, !entry.variants.isEmpty {
            fieldRow(tr("Variant", "Variant")) {
                Picker(tr("Variant", "Variant"), selection: $detailDraft.variantLabel) {
                    Text(tr("Not specified", "Ikke angitt")).tag("")
                    ForEach(entry.variants, id: \.self) { variant in
                        Text(variant).tag(variant)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        } else {
            textRow(category == .watch ? tr("Case size", "Størrelse") : tr("Variant", "Variant"),
                    text: $detailDraft.variantLabel)
        }
        Divider()
    }

    @ViewBuilder
    private var colorRows: some View {
        if category == .shoes && !manualColor {
            shoeColorRows
        } else if manualColor {
            textRow(tr("Color", "Farge"), text: $detailDraft.colorName)
            linkButton(tr("Choose from colors", "Velg fra farger")) {
                manualColor = false
            }
        } else {
            fieldRow(tr("Color", "Farge")) {
                Menu {
                    Button(tr("Not specified", "Ikke angitt")) {
                        detailDraft.colorName = ""
                    }
                    Divider()
                    ForEach(Self.colorChoices) { color in
                        Button(color.title) {
                            // Keep the second colour when the first changes.
                            detailDraft.colorName = ([color.english] + colorParts.dropFirst()).joined(separator: "/")
                        }
                    }
                    Divider()
                    Button {
                        manualColor = true
                    } label: {
                        Label(tr("Enter manually", "Legg inn manuelt"), systemImage: "square.and.pencil")
                    }
                } label: {
                    pickerValue(detailDraft.colorName.isEmpty ? "" : selectedColorTitle, model: nil)
                }
            }
        }
    }

    @ViewBuilder
    private var shoeColorRows: some View {
        ProfileGearShoeArtwork(
            color: .resolve(detailDraft.colorName),
            secondColor: ProfileGearShoeColor.secondary(detailDraft.colorName)
        )
        .frame(height: 110)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityHidden(true)

        swatchRow(
            tr("Shoe color", "Farge på sko"),
            selected: colorParts.first
        ) { name in
            detailDraft.colorName = ([name] + colorParts.dropFirst()).joined(separator: "/")
        }

        swatchRow(
            tr("Sole color", "Farge på såle"),
            selected: colorParts.count > 1 ? colorParts[1] : nil,
            noneTitle: tr("Same as shoe", "Samme som sko"),
            onNone: { setSecondColor(nil) }
        ) { name in
            setSecondColor(name)
        }
        .disabled(colorParts.isEmpty)
        .opacity(colorParts.isEmpty ? 0.45 : 1)

        linkButton(tr("Enter manually", "Legg inn manuelt")) {
            manualColor = true
        }
    }

    private func swatchRow(
        _ title: String,
        selected: String?,
        noneTitle: String? = nil,
        onNone: (() -> Void)? = nil,
        onSelect: @escaping (String) -> Void
    ) -> some View {
        let current = Self.colorChoices.first { choice in
            selected.map { choice.matches($0) } ?? false
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(current?.title ?? selected ?? noneTitle ?? tr("Choose", "Velg"))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .font(.subheadline)

            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    if let noneTitle, let onNone {
                        swatchButton(noneTitle, fill: nil, isSelected: selected == nil, action: onNone)
                    }
                    ForEach(Self.colorChoices) { choice in
                        swatchButton(
                            choice.title,
                            fill: ProfileGearShoeColor.resolve(choice.english).tint,
                            isSelected: current?.english == choice.english
                        ) {
                            onSelect(choice.english)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.vertical, 6)
    }

    private func swatchButton(
        _ name: String,
        fill: Color?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                if let fill {
                    Circle().fill(fill)
                } else {
                    Image(systemName: "nosign")
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.8)
            }
            .frame(width: 30, height: 30)
            .padding(4)
            .overlay {
                if isSelected {
                    Circle().strokeBorder(ATHLTHGearStage.gold, lineWidth: 2)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Two colours are stored as "Black/White" in the one colour field.
    private var colorParts: [String] {
        detailDraft.colorName.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private var secondColorTitle: String {
        colorParts.count > 1 ? ProfileGearShoeColor.localizedName(colorParts[1]) : ""
    }

    private func setSecondColor(_ name: String?) {
        guard let first = colorParts.first else { return }
        detailDraft.colorName = name.map { first + "/" + $0 } ?? first
    }

    private func selectCatalogBrand(
        _ brand: String
    ) {
        detailDraft.brand = brand
        detailDraft.model = ""
        detailDraft.variantLabel = ""
        detailDraft.catalogItemID = nil
        manualBrand = false
        manualModel = false
    }

    private func selectCatalogEntry(
        _ item: GearCatalogEntry
    ) {
        // Bundled choices are not Supabase rows; never send their
        // synthetic IDs to the catalog_item_id database foreign key.
        detailDraft.catalogItemID =
            catalog.isBuiltIn(item) ? nil : item.id
        detailDraft.brand = item.brand
        detailDraft.model = item.model
        detailDraft.variantLabel = ""
        manualBrand = false
        manualModel = false

        let generatedName = item.displayName

        if name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty ||
            name == lastAutoName {
            name = generatedName
        }

        lastAutoName = generatedName
    }

    private func reconcileCatalogSelection() {
        if let matched = catalog.matchingEntry(
            category: category,
            brand: detailDraft.brand,
            model: detailDraft.model
        ) {
            if !catalog.isBuiltIn(matched) {
                detailDraft.catalogItemID =
                    detailDraft.catalogItemID ?? matched.id
            }
            // Preserve an existing stored catalog FK when offline;
            // new built-in choices are saved by brand and model only.
            manualBrand = false
            manualModel = false
            return
        }

        manualBrand = !detailDraft.brand.isEmpty &&
            !catalogBrands.contains {
                $0.compare(
                    detailDraft.brand,
                    options: [
                        .caseInsensitive,
                        .diacriticInsensitive
                    ]
                ) == .orderedSame
            }

        manualModel =
            !detailDraft.model.isEmpty &&
            catalog.matchingEntry(
                category: category,
                brand: detailDraft.brand,
                model: detailDraft.model
            ) == nil
    }

    @ViewBuilder
    private var preview: some View {
        if let imageData,
           let image = UIImage(data: imageData) {
            ownPhoto(Image(uiImage: image))
        } else if let existing,
                  let value = existing.imageURL,
                  let url = URL(string: value) {
            ATHLTHStorageImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    ownPhoto(image)
                default:
                    defaultPreview
                }
            }
        } else {
            defaultPreview
        }
    }

    private func ownPhoto(_ image: Image) -> some View {
        image
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(height: 150)
    }

    private var defaultPreview: some View {
        ProfileGearArtwork(
            category: category,
            brand: detailDraft.brand,
            model: detailDraft.model.isEmpty ? name : detailDraft.model,
            color: detailDraft.colorName,
            symbolSize: 54
        )
        .frame(width: 164, height: 164)
        .shadow(color: .black.opacity(0.45), radius: 16, y: 12)
    }

    private func save() async {
        saving = true
        localError = nil
        defer { saving = false }

        if hasPurchasedDate {
            detailDraft.purchasedAt =
                detailDraft.purchasedAt ?? Date()
        } else {
            detailDraft.purchasedAt = nil
        }

        if hasFirstUsedDate {
            detailDraft.firstUsedAt =
                detailDraft.firstUsedAt ?? Date()
        } else {
            detailDraft.firstUsedAt = nil
        }

        if let purchased = detailDraft.purchasedAt,
           let firstUsed = detailDraft.firstUsedAt,
           firstUsed < Calendar.current.startOfDay(
                for: purchased
           ) {
            localError =
                ATHLTHLocalization.choose(english: "First used date cannot be before the purchase date.", norwegian: "Datoen for første bruk kan ikke være før kjøpsdatoen.")
            return
        }

        if category == .shoes {
            let cleanTarget = replacementTargetText
                .replacingOccurrences(of: ",", with: ".")
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

            if cleanTarget.isEmpty {
                detailDraft.replacementTargetKM = nil
            } else if let target = Double(cleanTarget),
                      target > 0,
                      target <= 5_000 {
                detailDraft.replacementTargetKM = target
            } else {
                localError =
                    ATHLTHLocalization.choose(english: "Replacement target must be between 1 and 5000 km.", norwegian: "Grensen for bytte må være mellom 1 og 5000 km.")
                return
            }
        } else {
            detailDraft.replacementTargetKM = nil
            detailDraft.isDefaultForRunning = false
        }

        let ok: Bool

        if let existing {
            ok = await gear.update(
                existing,
                name: name,
                jpegData: imageData,
                showOnProfile: showOnProfile,
                useAsStandard: useAsStandard,
                detailDraft: detailDraft
            )
        } else {
            ok = await gear.add(
                name: name,
                category: category,
                jpegData: imageData,
                showOnProfile: showOnProfile,
                useAsStandard: useAsStandard,
                detailDraft: detailDraft
            )
        }

        if ok {
            notifications.syncGearUsageAlerts(
                from: gear
            )
            dismiss()
        }
    }

    private func compactDuration(
        _ seconds: TimeInterval
    ) -> String {
        let minutes = max(
            Int((seconds / 60).rounded()),
            0
        )

        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            return remainder == 0
                ? "\(hours)h"
                : "\(hours)h \(remainder)m"
        }

        return "\(minutes)m"
    }
}
