import CryptoKit
import Foundation

/// What the athlete has made or saved. Kept on the account, one row per item.
enum ATHLTHAccountLibraryKind: String, Codable, CaseIterable {
    case exercise
    case interval
    case runningWorkout = "running_workout"
    case savedWorkout = "saved_workout"
    case route
    case tools
    case trainingPlace = "training_place"
    /// Training places and meeting points in one plan or single workout. The
    /// plan document itself never holds addresses, so a plan can be shared.
    case planPlaces = "plan_places"
}

struct ATHLTHAccountLibraryKey: Hashable {
    let kind: ATHLTHAccountLibraryKind
    let id: UUID

    var text: String { kind.rawValue + "/" + id.uuidString.lowercased() }
}

/// An item is only deleted from the account after the athlete deleted it.
/// Something that is merely missing on a phone is brought back instead.
enum ATHLTHAccountLibraryDeletions {
    static let storageName = "accountLibraryDeletions"

    static func record(_ kind: ATHLTHAccountLibraryKind, _ id: UUID, userID: UUID, defaults: UserDefaults = .standard) {
        var all = load(userID: userID, defaults: defaults)
        all.insert(ATHLTHAccountLibraryKey(kind: kind, id: id).text)
        AccountLocalStorage.write(all, name: storageName, userID: userID, defaults: defaults)
    }

    static func load(userID: UUID, defaults: UserDefaults = .standard) -> Set<String> {
        AccountLocalStorage.read(Set<String>.self, name: storageName, userID: userID, defaults: defaults) ?? []
    }

    static func forget(_ keys: Set<String>, userID: UUID, defaults: UserDefaults = .standard) {
        let all = load(userID: userID, defaults: defaults)
        guard !all.isDisjoint(with: keys) else { return }
        AccountLocalStorage.write(all.subtracting(keys), name: storageName, userID: userID, defaults: defaults)
    }
}

/// What this phone and the account last agreed on for one item.
struct ATHLTHAccountLibraryAgreement: Codable, Equatable {
    var fingerprint: String
    var stamp: String
    var image: String?
}

enum ATHLTHAccountLibraryAction: Equatable {
    /// `merge` means that both sides have a version and neither is known to be older.
    case none, forget, download, upload, merge, deleteOnAccount, deleteHere

    static func choose(local: String?, deletedHere: Bool, remoteStamp: String?, remoteDeleted: Bool,
                       agreed: ATHLTHAccountLibraryAgreement?) -> Self {
        let remoteChanged = agreed?.stamp != remoteStamp
        guard let local else {
            guard remoteStamp != nil, !remoteDeleted else { return agreed == nil && !deletedHere ? .none : .forget }
            return deletedHere && (agreed == nil || !remoteChanged) ? .deleteOnAccount : .download
        }
        let localChanged = agreed?.fingerprint != local
        guard remoteStamp != nil else { return .upload }
        if remoteDeleted { return localChanged ? .upload : .deleteHere }
        if !remoteChanged { return localChanged ? .upload : .none }
        return localChanged ? .merge : .download
    }
}

/// The form an item has on the account. Paths on this phone are replaced, and
/// a few private or temporary details never leave it.
enum ATHLTHAccountLibraryDocument {
    static let mediaPrefix = "athlth-media:///"

    /// Recovery snapshots, as for training plans.
    static let deviceOnlyKeys: Set<String> = [
        "dailyAlternativeOriginal",
        "recoveryOriginalExercises", "recoveryAdjustedExercises", "recoveryOriginalBlocks",
        "recoveryAdjustedBlocks", "recoveryOriginalDurationMinutes", "recoveryAdjustedDurationMinutes",
        "recoveryAdjustedAt"
    ]

    static func value<T: Encodable>(of item: T) -> ATHLTHPreferenceValue? {
        guard let data = try? JSONEncoder().encode(item) else { return nil }
        return try? JSONDecoder().decode(ATHLTHPreferenceValue.self, from: data)
    }

    static func decode<T: Decodable>(_ type: T.Type, from value: ATHLTHPreferenceValue) -> T? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func fingerprint(_ value: ATHLTHPreferenceValue) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(value) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func imageFilename(_ id: UUID) -> String { id.uuidString + ".image" }

    /// `ownImage` is the item's own picture, with the version of its content.
    static func accountForm(_ value: ATHLTHPreferenceValue, kind: ATHLTHAccountLibraryKind,
                            ownImage: (filename: String, version: String?)? = nil) -> ATHLTHPreferenceValue {
        var source = value
        if kind == .savedWorkout, case .object(let fields) = value {
            source = .object(fields.filter { !deviceOnlyKeys.contains($0.key) })
        }
        return replacingStrings(in: source) { text in
            guard text.hasPrefix("file://") else { return text }
            guard let url = URL(string: text), url.path.contains("/CustomMedia/"),
                  !url.lastPathComponent.hasPrefix("exercise-video-") else { return nil }
            let name = url.lastPathComponent
            guard let ownImage, ownImage.filename == name else { return mediaPrefix + name }
            return ownImage.version.map { mediaPrefix + name + "?v=" + $0 }
        } ?? source
    }

    /// Back to this phone's paths, keeping what only this phone knows.
    static func phoneForm(_ remote: ATHLTHPreferenceValue, keeping local: ATHLTHPreferenceValue?,
                          mediaDirectory: URL?) -> ATHLTHPreferenceValue {
        let mapped = replacingStrings(in: remote) { text in
            guard text.hasPrefix(mediaPrefix) else { return text }
            guard let name = mediaName(text), let mediaDirectory else { return nil }
            return mediaDirectory.appendingPathComponent(name).absoluteString
        } ?? remote
        guard case .object(var fields) = mapped, case .object(let old)? = local else { return mapped }
        for key in deviceOnlyKeys where fields[key] == nil { fields[key] = old[key] }
        keepFiles(from: old, in: &fields)
        if case .object(var details)? = fields["studioMetadata"], case .object(let oldDetails)? = old["studioMetadata"] {
            keepFiles(from: oldDetails, in: &details)
            fields["studioMetadata"] = .object(details)
        }
        return .object(fields)
    }

    private static func keepFiles(from old: [String: ATHLTHPreferenceValue], in fields: inout [String: ATHLTHPreferenceValue]) {
        for key in ["imageURL", "videoURL"] where fields[key] == nil {
            if case .string(let text)? = old[key], text.hasPrefix("file://") { fields[key] = old[key] }
        }
    }

    /// Only a plain file name is accepted, never a path.
    static func mediaName(_ text: String) -> String? {
        guard text.hasPrefix(mediaPrefix) else { return nil }
        let name = String(text.dropFirst(mediaPrefix.count).prefix { $0 != "?" })
        guard !name.isEmpty, !name.contains("/"), !name.contains("..") else { return nil }
        return name
    }

    /// The version of the item's own picture, when it has one.
    static func imageVersion(in value: ATHLTHPreferenceValue, id: UUID) -> String? {
        guard case .object(let fields) = value else { return nil }
        var texts = [fields["imageURL"]]
        if case .object(let details)? = fields["studioMetadata"] { texts.append(details["imageURL"]) }
        for case .string(let text)? in texts {
            guard mediaName(text)?.uppercased() == imageFilename(id).uppercased(),
                  let range = text.range(of: "?v=") else { continue }
            let version = String(text[range.upperBound...])
            if version.count == 64, version.allSatisfy(\.isHexDigit) { return version }
        }
        return nil
    }

    /// Returning nil removes the field.
    private static func replacingStrings(in value: ATHLTHPreferenceValue,
                                         _ change: (String) -> String?) -> ATHLTHPreferenceValue? {
        switch value {
        case .string(let text): return change(text).map { .string($0) }
        case .array(let items): return .array(items.compactMap { replacingStrings(in: $0, change) })
        case .object(let fields): return .object(fields.compactMapValues { replacingStrings(in: $0, change) })
        case .null, .bool, .number: return value
        }
    }
}

/// Where the workouts of one plan take place. Only the owner can read it.
struct ATHLTHAccountPlanPlaces: Codable, Hashable {
    struct Place: Codable, Hashable {
        var meetingPoint: PlannedWorkoutMeetingPoint?
        var trainingPlace: ATHLTHTrainingPlace?
    }

    /// The key is the workout's id.
    var workouts: [String: Place] = [:]

    init() {}

    init(_ plan: TrainingPlan) {
        for week in plan.weeks {
            for day in week.days {
                for workout in day.sessions where workout.meetingPoint != nil || workout.plannedTrainingPlace != nil {
                    workouts[Self.key(workout.id)] = Place(
                        meetingPoint: workout.meetingPoint, trainingPlace: workout.plannedTrainingPlace)
                }
            }
        }
    }

    func applied(to workout: PlannedSession) -> PlannedSession {
        let place = workouts[Self.key(workout.id)]
        var result = workout
        result.meetingPoint = place?.meetingPoint
        result.plannedTrainingPlace = place?.trainingPlace
        return result
    }

    func applied(to plan: TrainingPlan) -> TrainingPlan {
        var result = plan
        for week in result.weeks.indices {
            for day in result.weeks[week].days.indices {
                let workouts = result.weeks[week].days[day].sessions
                result.weeks[week].days[day].sessions = workouts.map { applied(to: $0) }
            }
        }
        return result
    }

    /// Changed on two phones: this phone's choice wins, and none is lost.
    func merged(with account: Self) -> Self {
        var result = self
        result.workouts.merge(account.workouts) { own, other in
            Place(meetingPoint: own.meetingPoint ?? other.meetingPoint,
                  trainingPlace: own.trainingPlace ?? other.trainingPlace)
        }
        return result
    }

    private static func key(_ id: UUID) -> String { id.uuidString.lowercased() }
}

extension ATHLTHAccountLibraryAction {
    /// Places belong to a plan. A plan that is missing on this phone, perhaps
    /// because it has not arrived yet, never removes them from the account.
    static func choosePlaces(local: String?, planIsHere: Bool, deletedHere: Bool, remoteStamp: String?,
                             remoteDeleted: Bool, agreed: ATHLTHAccountLibraryAgreement?) -> Self {
        guard planIsHere else {
            if deletedHere, remoteStamp != nil, !remoteDeleted { return .deleteOnAccount }
            return agreed != nil || deletedHere ? .forget : .none
        }
        let action = choose(local: local, deletedHere: false, remoteStamp: remoteStamp,
                            remoteDeleted: remoteDeleted, agreed: agreed)
        // The plan was deleted on another phone and is about to leave this one too.
        return action == .deleteHere ? .none : action
    }
}

/// Races, fuel plan and gear service. The private diary is not part of this.
struct ATHLTHAccountToolsDocument: Codable, Equatable {
    var races: [AthleteRace]
    var fuel: AthleteFuelPlan
    var fuelVoiceEnabled: Bool?
    var gearRules: [String: AthleteGearRule]
    var services: [AthleteGearService]
    var loadNotifications: Bool

    init(_ data: AthleteToolsData) {
        races = data.races
        fuel = data.fuel
        fuelVoiceEnabled = data.fuelVoiceEnabled
        gearRules = Dictionary(uniqueKeysWithValues: data.gearRules.map { ($0.key.uuidString, $0.value) })
        services = data.services
        loadNotifications = data.loadNotifications
    }

    func applied(to data: AthleteToolsData) -> AthleteToolsData {
        var result = data
        result.races = races
        result.fuel = fuel
        result.fuelVoiceEnabled = fuelVoiceEnabled
        result.gearRules = Dictionary(gearRules.compactMap { key, rule in UUID(uuidString: key).map { ($0, rule) } },
                                      uniquingKeysWith: { first, _ in first })
        result.services = services
        result.loadNotifications = loadNotifications
        return result
    }

    /// Two phones that both have entries end up with all of them.
    func merged(with account: Self) -> Self {
        var result = self
        let races = Set(self.races.map(\.id)), services = Set(self.services.map(\.id))
        result.races += account.races.filter { !races.contains($0.id) }
        result.services += account.services.filter { !services.contains($0.id) }
        result.gearRules.merge(account.gearRules) { own, _ in own }
        if fuel == AthleteFuelPlan() { result.fuel = account.fuel }
        result.fuelVoiceEnabled = fuelVoiceEnabled ?? account.fuelVoiceEnabled
        result.loadNotifications = loadNotifications || account.loadNotifications
        return result
    }
}
