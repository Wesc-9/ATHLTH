import Combine
import CryptoKit
import Foundation
import Supabase

/// Shown in Settings. Separate from the store, so that only that page is
/// redrawn when a check starts or ends.
@MainActor
final class ATHLTHAccountLibraryStatus: ObservableObject {
    @Published fileprivate(set) var isSyncing = false
    @Published fileprivate(set) var lastSuccessfulSync: Date?
}

/// Keeps own exercises, intervals, running workouts, saved workouts, routes,
/// training places and athlete tools on the account. The phone holds a copy that works offline.
@MainActor
final class ATHLTHAccountLibrarySyncStore: ObservableObject {
    nonisolated static let toolsDidChange = Notification.Name("athlthAthleteToolsDidChange")

    private typealias Key = ATHLTHAccountLibraryKey
    private typealias Document = ATHLTHAccountLibraryDocument

    private struct IndexRow: Decodable {
        let kind: String
        let item_id: UUID
        let deleted: Bool
        let updated_at: String
    }
    private struct BodyRow: Decodable {
        let kind: String
        let item_id: UUID
        let body: ATHLTHPreferenceValue?
        let updated_at: String
    }
    private struct Upload: Encodable {
        let user_id: UUID
        let kind: String
        let item_id: UUID
        let body: ATHLTHPreferenceValue
        let deleted = false
        enum CodingKeys: String, CodingKey { case user_id, kind, item_id, body, deleted }
    }
    private struct Removal: Encodable {
        let user_id: UUID
        let kind: String
        let item_id: UUID
        let deleted = true
        enum CodingKeys: String, CodingKey { case user_id, kind, item_id, deleted }
    }
    private struct LocalItem {
        let raw: ATHLTHPreferenceValue
        let body: ATHLTHPreferenceValue
        let fingerprint: String
        var image: String?
        var imageFile: URL?
        /// The item has a picture, but the file is gone from this phone.
        var lostImage = false
    }

    private static let agreementsName = "accountLibraryAgreements"
    private static let table = "athlth_account_library"
    private static let bucket = "exercise-media"
    private static let maximumImageBytes = 10_000_000
    private static let maximumBodyBytes = 5_000_000

    private var client: SupabaseClient { SupabaseEnvironment.client }
    private var account: UUID?
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var busy = false { didSet { if status.isSyncing != busy { status.isSyncing = busy } } }
    private var pending = false
    let status = ATHLTHAccountLibraryStatus()
    private var lastSuccess: Date? { didSet { status.lastSuccessfulSync = lastSuccess } }
    private var toolsChange: AnyCancellable?
    private var memo: [Key: (source: AnyHashable, item: LocalItem)] = [:]
    private var imageVersions: [String: (size: Int, date: Date, version: String)] = [:]
    /// Plans and single workouts on this phone, as of the last `localItems`.
    private var planIDs: Set<UUID> = []
    private weak var session: AppSessionStore?
    private weak var exercises: ExerciseLibraryStore?
    private weak var running: RunningWorkoutLibraryStore?

    func switchAccount(_ userID: UUID?) {
        guard account != userID else { return }
        task?.cancel()
        task = nil
        busy = false
        pending = false
        lastSuccess = nil
        memo = [:]
        generation = UUID()
        account = userID
    }

    /// `minimumInterval` is for the regular check for changes from another phone.
    func scheduleSync(session: AppSessionStore, exercises: ExerciseLibraryStore, running: RunningWorkoutLibraryStore,
                      minimumInterval: TimeInterval = 0) {
        guard session.signedIn, !session.previewModeEnabled else { return }
        #if targetEnvironment(simulator)
        guard !ATHLTHStoreDemo.isActive else { return }
        #endif
        self.session = session
        self.exercises = exercises
        self.running = running
        switchAccount(session.profile.userID)
        if toolsChange == nil {
            toolsChange = NotificationCenter.default.publisher(for: Self.toolsDidChange)
                .sink { [weak self] _ in Task { @MainActor [weak self] in self?.schedule() } }
        }
        if let lastSuccess, Date().timeIntervalSince(lastSuccess) < minimumInterval { return }
        schedule()
    }

    /// The athlete asked for a check, so it starts at once.
    func syncNow(session: AppSessionStore, exercises: ExerciseLibraryStore, running: RunningWorkoutLibraryStore) async {
        guard session.signedIn, !session.previewModeEnabled else { return }
        self.session = session
        self.exercises = exercises
        self.running = running
        switchAccount(session.profile.userID)
        guard !busy else { return }
        task?.cancel()
        task = nil
        await sync()
    }

    private func schedule() {
        guard account != nil else { return }
        if busy { pending = true; return }
        task?.cancel()
        task = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            await self?.sync()
        }
    }

    // MARK: Sync

    private func sync() async {
        guard ATHLTHNetworkAvailability.permitsNetworkAttempt, let userID = account, let session, let exercises, let running,
              session.signedIn, !session.previewModeEnabled, session.profile.userID == userID,
              exercises.libraryOwnerID == userID, running.libraryOwnerID == userID,
              client.auth.currentUser?.id == userID, !busy,
              // Nothing is replaced while a workout is recording.
              ATHLTHWorkoutRecordingArbiter.allowsTrainingRestore else { return }
        let run = generation
        busy = true
        defer {
            if generation == run {
                busy = false
                if pending { pending = false; schedule() }
            }
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && generation == run && account == userID && client.auth.currentUser?.id == userID &&
                session.profile.userID == userID && ATHLTHWorkoutRecordingArbiter.allowsTrainingRestore
        }

        do {
            let remote = try await loadIndex(userID)
            await prepareLocalItems()
            guard isCurrent() else { return }

            // Read what is needed first, so that the decision itself is made in one step.
            var agreements = loadAgreements(userID)
            var local = localItems(userID)
            var deletions = ATHLTHAccountLibraryDeletions.load(userID: userID)
            var wanted: [Key] = []
            for key in Set(local.keys).union(remote.keys) {
                let next = action(key, local, remote, agreements, deletions)
                if next == .download || next == .merge { wanted.append(key) }
            }
            let bodies = try await loadBodies(wanted, userID)
            guard isCurrent() else { return }
            let images = await loadImages(bodies, userID)
            guard isCurrent() else { return }

            local = localItems(userID)
            deletions = ATHLTHAccountLibraryDeletions.load(userID: userID)
            var incoming: [Key: ATHLTHPreferenceValue] = [:]
            var removedHere: Set<Key> = []
            var removedOnAccount: [Key] = []
            var forgotten: Set<String> = []
            var outgoing: [Key] = []

            for key in Set(local.keys).union(remote.keys) {
                switch action(key, local, remote, agreements, deletions) {
                case .none: break
                case .forget:
                    agreements[key.text] = nil
                    forgotten.insert(key.text)
                case .deleteOnAccount: removedOnAccount.append(key)
                case .deleteHere: removedHere.insert(key)
                case .upload: outgoing.append(key)
                case .download:
                    guard let row = bodies[key], let body = row.body, row.updated_at == remote[key]?.updated_at,
                          hasImage(body, key, images, local[key]) else { continue }
                    incoming[key] = body
                case .merge:
                    guard let row = bodies[key], let body = row.body, let own = local[key] else { continue }
                    if body == own.body {
                        agreements[key.text] = ATHLTHAccountLibraryAgreement(fingerprint: own.fingerprint, stamp: row.updated_at, image: own.image)
                    } else if key.kind == .tools {
                        if let mine = Document.decode(ATHLTHAccountToolsDocument.self, from: own.body),
                           let theirs = Document.decode(ATHLTHAccountToolsDocument.self, from: body),
                           let merged = Document.value(of: mine.merged(with: theirs)) {
                            incoming[key] = merged
                            outgoing.append(key)
                        }
                    } else if key.kind == .planPlaces {
                        if let mine = Document.decode(ATHLTHAccountPlanPlaces.self, from: own.body),
                           let theirs = Document.decode(ATHLTHAccountPlanPlaces.self, from: body),
                           let merged = Document.value(of: mine.merged(with: theirs)) {
                            incoming[key] = merged
                            outgoing.append(key)
                        }
                    } else {
                        // The account keeps the version that is replaced.
                        outgoing.append(key)
                    }
                }
                if local[key] != nil, deletions.contains(key.text) { forgotten.insert(key.text) }
            }

            for key in incoming.keys {
                if let data = images[key] { _ = try? exercises.saveCustomImageData(data, exerciseID: key.id) }
            }
            let stored = apply(incoming, local: local, userID: userID)
            removeHere(removedHere, userID: userID)
            for key in removedHere {
                agreements[key.text] = nil
                forgotten.insert(key.text)
            }
            session.rememberRemovedRoutes(remote.filter { $0.key.kind == .route && $0.value.deleted }.map(\.key.id))
            ATHLTHAccountLibraryDeletions.forget(forgotten, userID: userID)
            // Agree on what was actually stored, not on what was received.
            if !incoming.isEmpty { local = localItems(userID) }
            for key in stored where !outgoing.contains(key) {
                guard let item = local[key], let stamp = remote[key]?.updated_at else { continue }
                agreements[key.text] = ATHLTHAccountLibraryAgreement(fingerprint: item.fingerprint, stamp: stamp, image: item.image)
            }
            save(agreements, userID)

            if !removedOnAccount.isEmpty {
                try await deleteOnAccount(removedOnAccount, agreements: agreements, userID: userID)
                guard isAccount(userID, run) else { return }
                for key in removedOnAccount { agreements[key.text] = nil }
                save(agreements, userID)
                ATHLTHAccountLibraryDeletions.forget(Set(removedOnAccount.map(\.text)), userID: userID)
            }

            var ready: [(Key, LocalItem)] = []
            for key in outgoing {
                guard let item = local[key] else { continue }
                if let image = item.image, image != agreements[key.text]?.image, let file = item.imageFile {
                    guard let data = try? Data(contentsOf: file) else { continue }
                    try await client.storage.from(Self.bucket).upload(
                        path: Self.imagePath(userID, key.id, image), file: data,
                        options: FileOptions(contentType: "application/octet-stream", upsert: true))
                    guard isAccount(userID, run) else { return }
                }
                ready.append((key, item))
            }
            for start in stride(from: 0, to: ready.count, by: 20) {
                let batch = Array(ready[start..<min(start + 20, ready.count)])
                let rows = try await upload(batch, userID)
                guard isAccount(userID, run) else { return }
                for (key, item) in batch {
                    guard let stamp = rows[key] else { continue }
                    agreements[key.text] = ATHLTHAccountLibraryAgreement(fingerprint: item.fingerprint, stamp: stamp, image: item.image)
                }
                save(agreements, userID)
            }
            lastSuccess = Date()
        } catch {
            // Everything is still on the phone and is sent on the next attempt.
        }
    }

    private func isAccount(_ userID: UUID, _ run: UUID) -> Bool {
        generation == run && account == userID && client.auth.currentUser?.id == userID
    }

    private func action(_ key: Key, _ local: [Key: LocalItem], _ remote: [Key: IndexRow],
                        _ agreements: [String: ATHLTHAccountLibraryAgreement], _ deletions: Set<String>) -> ATHLTHAccountLibraryAction {
        let row = remote[key]
        if key.kind == .planPlaces {
            return ATHLTHAccountLibraryAction.choosePlaces(
                local: local[key]?.fingerprint, planIsHere: planIDs.contains(key.id),
                deletedHere: deletions.contains(key.text), remoteStamp: row?.updated_at,
                remoteDeleted: row?.deleted ?? false, agreed: agreements[key.text])
        }
        // A lost picture is fetched again rather than removed from the account.
        if local[key]?.lostImage == true, let row, !row.deleted { return .download }
        return ATHLTHAccountLibraryAction.choose(local: local[key]?.fingerprint, deletedHere: deletions.contains(key.text),
                       remoteStamp: row?.updated_at, remoteDeleted: row?.deleted ?? false, agreed: agreements[key.text])
    }

    // MARK: Account

    private func makeKey(_ kind: String, _ id: UUID) -> Key? {
        ATHLTHAccountLibraryKind(rawValue: kind).map { Key(kind: $0, id: id) }
    }

    private func loadIndex(_ userID: UUID) async throws -> [Key: IndexRow] {
        var result: [Key: IndexRow] = [:]
        var start = 0
        while true {
            let rows: [IndexRow] = try await client.from(Self.table).select("kind,item_id,deleted,updated_at")
                .eq("user_id", value: userID).order("kind").order("item_id")
                .range(from: start, to: start + 999).execute().value
            for row in rows { if let key = makeKey(row.kind, row.item_id) { result[key] = row } }
            guard rows.count == 1000 else { return result }
            start += 1000
        }
    }

    private func loadBodies(_ keys: [Key], _ userID: UUID) async throws -> [Key: BodyRow] {
        var result: [Key: BodyRow] = [:]
        for start in stride(from: 0, to: keys.count, by: 25) {
            let ids = Set(keys[start..<min(start + 25, keys.count)].map { $0.id.uuidString.lowercased() })
            let rows: [BodyRow] = try await client.from(Self.table).select("kind,item_id,body,updated_at")
                .eq("user_id", value: userID).in("item_id", values: Array(ids)).execute().value
            for row in rows { if let key = makeKey(row.kind, row.item_id) { result[key] = row } }
        }
        return result
    }

    private func loadImages(_ bodies: [Key: BodyRow], _ userID: UUID) async -> [Key: Data] {
        var result: [Key: Data] = [:]
        for (key, row) in bodies where key.kind == .exercise || key.kind == .interval {
            guard let body = row.body, let version = Document.imageVersion(in: body, id: key.id),
                  self.version(of: Self.imageFile(key.id)) != version,
                  let data = try? await client.storage.from(Self.bucket)
                    .download(path: Self.imagePath(userID, key.id, version)),
                  Self.version(of: data) == version else { continue }
            result[key] = data
        }
        return result
    }

    /// An item waits until its picture has arrived too.
    private func hasImage(_ body: ATHLTHPreferenceValue, _ key: Key, _ images: [Key: Data], _ own: LocalItem?) -> Bool {
        guard let version = Document.imageVersion(in: body, id: key.id) else { return true }
        return images[key] != nil || self.version(of: Self.imageFile(key.id)) == version
    }

    private func upload(_ batch: [(Key, LocalItem)], _ userID: UUID) async throws -> [Key: String] {
        func send(_ part: [(Key, LocalItem)]) async throws -> [IndexRow] {
            try await client.from(Self.table).upsert(part.map { key, item in
                Upload(user_id: userID, kind: key.kind.rawValue, item_id: key.id, body: item.body)
            }, onConflict: "user_id,kind,item_id").select("kind,item_id,deleted,updated_at").execute().value
        }
        var rows: [IndexRow] = []
        do {
            rows = try await send(batch)
        } catch let error as PostgrestError {
            // One item that is refused must not hold back the others.
            guard batch.count > 1 else { throw error }
            for item in batch { rows += (try? await send([item])) ?? [] }
        }
        return Dictionary(rows.compactMap { row in makeKey(row.kind, row.item_id).map { ($0, row.updated_at) } },
                          uniquingKeysWith: { first, _ in first })
    }

    private func deleteOnAccount(_ keys: [Key], agreements: [String: ATHLTHAccountLibraryAgreement], userID: UUID) async throws {
        for start in stride(from: 0, to: keys.count, by: 50) {
            let part = keys[start..<min(start + 50, keys.count)]
            try await client.from(Self.table).upsert(part.map {
                Removal(user_id: userID, kind: $0.kind.rawValue, item_id: $0.id)
            }, onConflict: "user_id,kind,item_id").execute()
        }
        let images = keys.compactMap { key in
            agreements[key.text]?.image.map { Self.imagePath(userID, key.id, $0) }
        }
        if !images.isEmpty { _ = try? await client.storage.from(Self.bucket).remove(paths: images) }
    }

    // MARK: Phone

    /// Reading every route the first time takes a moment, so it is spread out.
    private func prepareLocalItems() async {
        guard let session, let running else { return }
        for (index, route) in session.savedRoutes.enumerated() {
            remember(Key(kind: .route, id: route.id), route)
            if index % 8 == 7 { await Task.yield() }
        }
        for (index, workout) in session.savedWorkoutTemplates.enumerated() {
            remember(Key(kind: .savedWorkout, id: workout.id), workout)
            if index % 8 == 7 { await Task.yield() }
        }
        for workout in running.customTemplates { remember(Key(kind: .runningWorkout, id: workout.id), workout) }
    }

    @discardableResult
    private func remember<T: Encodable & Hashable>(_ key: Key, _ source: T) -> LocalItem? {
        if let known = memo[key], known.source == AnyHashable(source) { return known.item }
        guard let item = makeItem(key, source) else { return nil }
        memo[key] = (AnyHashable(source), item)
        return item
    }

    private func makeItem<T: Encodable>(_ key: Key, _ source: T, image: URL? = nil) -> LocalItem? {
        guard let raw = Document.value(of: source) else { return nil }
        var version: String?
        var lost = false
        var file: URL?
        if let image, image.isFileURL, image.lastPathComponent == Document.imageFilename(key.id) {
            file = Self.imageFile(key.id)
            version = self.version(of: file)
            if version == nil { lost = file.map { !FileManager.default.fileExists(atPath: $0.path) } ?? true }
        }
        let body = Document.accountForm(raw, kind: key.kind,
                                        ownImage: file.map { (filename: $0.lastPathComponent, version: version) })
        guard let fingerprint = Document.fingerprint(body),
              let size = try? JSONEncoder().encode(body).count, size <= Self.maximumBodyBytes else { return nil }
        return LocalItem(raw: raw, body: body, fingerprint: fingerprint, image: version, imageFile: file, lostImage: lost)
    }

    private func localItems(_ userID: UUID) -> [Key: LocalItem] {
        guard let session, let exercises, let running else { return [:] }
        var result: [Key: LocalItem] = [:]
        for route in session.savedRoutes {
            let key = Key(kind: .route, id: route.id)
            result[key] = remember(key, route)
        }
        for workout in session.savedWorkoutTemplates {
            let key = Key(kind: .savedWorkout, id: workout.id)
            result[key] = remember(key, workout)
        }
        for workout in running.customTemplates {
            let key = Key(kind: .runningWorkout, id: workout.id)
            result[key] = remember(key, workout)
        }
        for entry in exercises.customExercises {
            let key = Key(kind: .exercise, id: entry.exercise.id)
            result[key] = makeItem(key, entry.exercise, image: entry.exercise.imageURL)
        }
        for interval in ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: userID) {
            let key = Key(kind: .interval, id: interval.id)
            result[key] = makeItem(key, interval, image: interval.studioMetadata?.imageURL)
        }
        for place in ATHLTHTrainingPlaceFavorites.load(userID: userID) {
            let key = Key(kind: .trainingPlace, id: place.id)
            result[key] = remember(key, place)
        }
        let agreements = loadAgreements(userID)
        let plans = session.accountSyncDocuments.filter { !$0.weeks.isEmpty }
        planIDs = Set(plans.map(\.id))
        for plan in plans {
            let key = Key(kind: .planPlaces, id: plan.id)
            let places = ATHLTHAccountPlanPlaces(plan)
            // A plan that has just arrived has no places yet; that is not a change.
            guard !places.workouts.isEmpty || agreements[key.text] != nil else { continue }
            result[key] = remember(key, places)
        }
        if let tools = AccountLocalStorage.read(AthleteToolsData.self, name: "athleteTools", userID: userID) {
            let key = Key(kind: .tools, id: userID)
            let document = ATHLTHAccountToolsDocument(tools)
            // Untouched tools on a new phone must not replace the account's.
            if document != ATHLTHAccountToolsDocument(AthleteToolsData()) || agreements[key.text] != nil {
                result[key] = makeItem(key, document)
            }
        }
        return result
    }

    /// Returns the items that were stored.
    private func apply(_ incoming: [Key: ATHLTHPreferenceValue], local: [Key: LocalItem], userID: UUID) -> Set<Key> {
        guard !incoming.isEmpty, let session, let exercises, let running else { return [] }
        var stored: Set<Key> = []
        func items<T: Decodable>(_ type: T.Type, _ kind: ATHLTHAccountLibraryKind, _ accept: (T, UUID) -> Bool) -> [T] {
            incoming.compactMap { key, body in
                guard key.kind == kind,
                      let item = Document.decode(type, from: Document.phoneForm(
                        body, keeping: local[key]?.raw, mediaDirectory: ExerciseLibraryStore.customMediaDirectory)),
                      accept(item, key.id) else { return nil }
                stored.insert(key)
                return item
            }
        }
        let ownExercises = items(Exercise.self, .exercise) { $0.id == $1 && $0.ownerID == userID && $0.origin == .custom }
        if !ownExercises.isEmpty { exercises.storeAccountCopies(ownExercises) }
        let intervals = items(ATHLTHWorkoutMainSection.self, .interval) { $0.id == $1 && $0.explicitlySavedAsExercise == true }
        if !intervals.isEmpty { ATHLTHWorkoutMainSectionLibrary.storeAccountCopies(intervals, userID: userID) }
        let runs = items(RunningWorkoutTemplate.self, .runningWorkout) { $0.id == $1 && !$0.isBuiltIn }
        if !runs.isEmpty { running.storeAccountCopies(runs) }
        let routes = items(TrainingRoute.self, .route) { $0.id == $1 && $0.ownerID == userID }
        let workouts = items(PlannedSession.self, .savedWorkout) { $0.id == $1 }
        if !routes.isEmpty || !workouts.isEmpty { session.storeAccountCopies(routes: routes, workouts: workouts) }
        let places = items(ATHLTHTrainingPlace.self, .trainingPlace) { $0.id == $1 }
        if !places.isEmpty { ATHLTHTrainingPlaceFavorites.storeAccountCopies(places, userID: userID) }
        var planPlaces: [UUID: ATHLTHAccountPlanPlaces] = [:]
        _ = items(ATHLTHAccountPlanPlaces.self, .planPlaces) { document, id in
            guard planIDs.contains(id) else { return false }
            planPlaces[id] = document
            return true
        }
        session.storeAccountPlaces(planPlaces)
        for tools in items(ATHLTHAccountToolsDocument.self, .tools, { _, id in id == userID }) {
            AthleteToolsStore.shared.storeAccountCopy(tools, userID: userID)
        }
        return stored
    }

    private func removeHere(_ keys: Set<Key>, userID: UUID) {
        for key in keys {
            switch key.kind {
            case .exercise: exercises?.deleteCustomExercise(key.id)
            case .interval: ATHLTHWorkoutMainSectionLibrary.removeExplicitExercise(key.id, userID: userID)
            case .runningWorkout: running?.delete(key.id)
            case .savedWorkout: session?.deleteSavedWorkoutTemplate(key.id)
            case .route: session?.deleteSavedRoute(key.id)
            case .trainingPlace: ATHLTHTrainingPlaceFavorites.remove(key.id, userID: userID)
            case .tools, .planPlaces: break
            }
        }
    }

    // MARK: Pictures

    private static func imageFile(_ id: UUID) -> URL? {
        ExerciseLibraryStore.customMediaDirectory?.appendingPathComponent(Document.imageFilename(id))
    }

    private static func imagePath(_ userID: UUID, _ id: UUID, _ version: String) -> String {
        "\(userID.uuidString.lowercased())/\(id.uuidString.lowercased())-\(version).image"
    }

    private static func version(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func version(of file: URL?) -> String? {
        guard let file, let values = try? FileManager.default.attributesOfItem(atPath: file.path),
              let size = (values[.size] as? NSNumber)?.intValue, let date = values[.modificationDate] as? Date,
              size > 0, size <= Self.maximumImageBytes else { return nil }
        if let known = imageVersions[file.path], known.size == size, known.date == date { return known.version }
        guard let data = try? Data(contentsOf: file) else { return nil }
        let version = Self.version(of: data)
        imageVersions[file.path] = (size, date, version)
        return version
    }

    // MARK: Agreements

    private func loadAgreements(_ userID: UUID) -> [String: ATHLTHAccountLibraryAgreement] {
        AccountLocalStorage.read([String: ATHLTHAccountLibraryAgreement].self, name: Self.agreementsName, userID: userID) ?? [:]
    }

    private func save(_ agreements: [String: ATHLTHAccountLibraryAgreement], _ userID: UUID) {
        guard agreements != loadAgreements(userID) else { return }
        AccountLocalStorage.write(agreements, name: Self.agreementsName, userID: userID)
    }
}
