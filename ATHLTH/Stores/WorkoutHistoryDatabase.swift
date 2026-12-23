import Foundation
import SQLite3

/// One protected database per account. A table exists only after the entire
/// legacy array has been decoded, imported and read back in one transaction.
enum WorkoutHistoryDatabase {
    enum Failure: Error { case storage, invalidHistory }
    private static let lock = NSLock()

    static func handles(_ name: String) -> Bool {
        name == "phoneHistory" || name == "strengthHistory"
    }

    private static func directory(_ owner: UUID) throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("ATHLTH/History/" + owner.uuidString, isDirectory: true)
    }

    static func remove(_ owner: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        let url = try directory(owner)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private static func execute(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.storage }
    }

    private static func statement(_ db: OpaquePointer, _ sql: String) throws -> OpaquePointer {
        var result: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &result, nil) == SQLITE_OK,
              let result else { throw Failure.storage }
        return result
    }

    private static func transaction<Value>(_ owner: UUID, _ action: (OpaquePointer) throws -> Value) throws -> Value {
        let start = ProcessInfo.processInfo.systemUptime
        var committed = false
        defer { ATHLTHRuntimeDiagnostics.record(.history, since: start, failed: !committed) }
        lock.lock()
        defer { lock.unlock() }
        guard !UserDefaults.standard.bool(forKey: AccountLocalStorage.key("deleted", userID: owner)) else {
            throw Failure.storage
        }
        var folder = try directory(owner)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        var handle: OpaquePointer?
        let status = sqlite3_open(folder.appendingPathComponent("history.sqlite").path, &handle)
        defer { sqlite3_close(handle) }
        guard status == SQLITE_OK, let db = handle else { throw Failure.storage }
        try execute(db, "BEGIN IMMEDIATE")
        do {
            let result = try action(db)
            try execute(db, "COMMIT")
            committed = true
            return result
        } catch {
            try? execute(db, "ROLLBACK")
            throw error
        }
    }

    private static func readRows<T: Codable & Identifiable>(_ type: T.Type, _ db: OpaquePointer,
        _ name: String) throws -> [T] where T.ID == UUID {
        let query = try statement(db, "SELECT id, payload FROM \(name) ORDER BY stamp DESC, rowid ASC")
        defer { sqlite3_finalize(query) }
        let decoder = JSONDecoder()
        var result: [T] = []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { return result }
            guard status == SQLITE_ROW, let key = sqlite3_column_text(query, 0),
                  let blob = sqlite3_column_blob(query, 1) else { throw Failure.storage }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(query, 1)))
            let row = try decoder.decode(T.self, from: data)
            guard row.id.uuidString == String(cString: key) else { throw Failure.invalidHistory }
            result.append(row)
        }
    }

    private static func put<T: Codable & Identifiable>(_ row: T, _ db: OpaquePointer, _ name: String) throws where T.ID == UUID {
        let stamp = (row as? PhoneWorkout)?.start ?? (row as? StrengthWorkoutLog)?.startedAt
        guard let stamp else { throw Failure.invalidHistory }
        let bytes = try JSONEncoder().encode(row)
        let sql = "INSERT OR REPLACE INTO \(name) VALUES ('\(row.id.uuidString)', ?, ?)"
        let query = try statement(db, sql)
        defer { sqlite3_finalize(query) }
        guard sqlite3_bind_double(query, 1, stamp.timeIntervalSince1970) == SQLITE_OK else { throw Failure.storage }
        try bytes.withUnsafeBytes { buffer in
            guard sqlite3_bind_blob64(query, 2, buffer.baseAddress, UInt64(buffer.count), nil) == SQLITE_OK else {
                throw Failure.storage
            }
            defer { sqlite3_clear_bindings(query) }
            guard sqlite3_step(query) == SQLITE_DONE else { throw Failure.storage }
        }
    }

    private static func replace<T: Codable & Identifiable>(_ rows: [T], _ db: OpaquePointer,
        _ name: String) throws where T.ID == UUID {
        guard handles(name), Set(rows.map(\.id)).count == rows.count else { throw Failure.invalidHistory }
        try execute(db, "DROP TABLE IF EXISTS \(name)")
        try execute(db, "CREATE TABLE \(name) (id TEXT PRIMARY KEY, stamp REAL NOT NULL, payload BLOB NOT NULL)")
        for row in rows { try put(row, db, name) }
        guard try readRows(T.self, db, name).count == rows.count else { throw Failure.invalidHistory }
    }

    private static func prepare<T: Codable & Identifiable>(_ type: T.Type, _ db: OpaquePointer,
        _ name: String, _ owner: UUID) throws where T.ID == UUID {
        guard handles(name) else { throw Failure.invalidHistory }
        let query = try statement(db, "SELECT 1 FROM sqlite_master WHERE type='table' AND name='\(name)'")
        defer { sqlite3_finalize(query) }
        switch sqlite3_step(query) {
        case SQLITE_ROW: return
        case SQLITE_DONE:
            let key = AccountLocalStorage.key(name, userID: owner)
            let old = UserDefaults.standard.object(forKey: key)
            guard old == nil || old is Data else { throw Failure.invalidHistory }
            let data = old as? Data ?? Data("[]".utf8)
            let rows = try JSONDecoder().decode([T].self, from: data)
            try replace(rows, db, name)
        default: throw Failure.storage
        }
    }

    /// Keep explicit deletions in the same protected account database.
    /// A crash between a history commit and removal of its finish receipt
    /// must not resurrect that recording. This table survives backup restore.
    private static func phoneDeletionIDs(_ db: OpaquePointer) throws -> Set<UUID> {
        try execute(db, "CREATE TABLE IF NOT EXISTS phoneHistoryDeleted (id TEXT PRIMARY KEY)")
        let query = try statement(db, "SELECT id FROM phoneHistoryDeleted")
        defer { sqlite3_finalize(query) }
        var result = Set<UUID>()
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { return result }
            guard status == SQLITE_ROW, let key = sqlite3_column_text(query, 0),
                  let id = UUID(uuidString: String(cString: key)) else { throw Failure.storage }
            result.insert(id)
        }
    }

    static func wasPhoneWorkoutDeleted(_ id: UUID, owner: UUID) throws -> Bool {
        try transaction(owner) { db in try phoneDeletionIDs(db).contains(id) }
    }

    static func deletePhoneWorkouts(matching identifiers: Set<UUID>, receipt: PhoneWorkout?, owner: UUID) throws -> [PhoneWorkout] {
        try transaction(owner) { db in
            try prepare(PhoneWorkout.self, db, "phoneHistory", owner)
            let current = try readRows(PhoneWorkout.self, db, "phoneHistory")
            let matching = current.filter { identifiers.contains($0.id) || $0.healthID.map(identifiers.contains) == true }
            var removed = Set(matching.map(\.id))
            // Only a known ATHLTH receipt can add a missing local identity.
            if let receipt, identifiers.contains(receipt.id) || receipt.healthID.map(identifiers.contains) == true {
                removed.insert(receipt.id)
            }
            _ = try phoneDeletionIDs(db)
            for id in removed {
                try execute(db, "INSERT OR IGNORE INTO phoneHistoryDeleted VALUES ('\(id.uuidString)')")
                try execute(db, "DELETE FROM phoneHistory WHERE id = '\(id.uuidString)'")
            }
            let tombstones = try phoneDeletionIDs(db)
            return current.filter { !tombstones.contains($0.id) }
        }
    }

    static func load<T: Codable & Identifiable>(_ type: T.Type, _ name: String, _ owner: UUID) throws -> [T] where T.ID == UUID {
        let rows = try transaction(owner) { db in
            try prepare(type, db, name, owner)
            let rows = try readRows(type, db, name)
            guard name == "phoneHistory" else { return rows }
            let tombstones = try phoneDeletionIDs(db)
            return rows.filter { !tombstones.contains($0.id) }
        }
        UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key(name, userID: owner))
        return rows
    }

    static func save<T: Codable & Identifiable>(_ rows: [T], _ name: String, _ owner: UUID,
        changed: T? = nil) throws where T.ID == UUID {
        try transaction(owner) { db in
            try prepare(T.self, db, name, owner)
            let deleted: Set<UUID> = name == "phoneHistory" ? (try phoneDeletionIDs(db)) : []
            if let changed {
                guard rows.contains(where: { $0.id == changed.id }), !deleted.contains(changed.id) else { throw Failure.invalidHistory }
                try put(changed, db, name)
            } else {
                // Never replace a partially unreadable history with an empty snapshot.
                _ = try readRows(T.self, db, name)
                try replace(rows.filter { !deleted.contains($0.id) }, db, name)
            }
        }
    }

    static func restore(_ records: [String: Data], owner: UUID) throws {
        // Missing history in a partial backup is not a request to erase a table.
        let phone = try records["phoneHistory"].map { try JSONDecoder().decode([PhoneWorkout].self, from: $0) }
        let strength = try records["strengthHistory"].map { try JSONDecoder().decode([StrengthWorkoutLog].self, from: $0) }
        guard phone != nil || strength != nil else { return }
        try transaction(owner) { db in
            if var phone {
                try prepare(PhoneWorkout.self, db, "phoneHistory", owner)
                let local = try readRows(PhoneWorkout.self, db, "phoneHistory")
                let deleted = try phoneDeletionIDs(db)
                phone.removeAll { deleted.contains($0.id) }
                let byID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
                for index in phone.indices {
                    guard let saved = byID[phone[index].id], saved.start == phone[index].start else { continue }
                    // Cloud snapshots deliberately omit device-only recording evidence.
                    phone[index].points = saved.points
                    phone[index].ghostTrack = saved.ghostTrack
                    phone[index].plannedRouteCoordinates = saved.plannedRouteCoordinates
                    phone[index].measuredActiveCalories = saved.measuredActiveCalories
                    phone[index].measuredAverageHeartRate = saved.measuredAverageHeartRate
                    phone[index].measuredMaximumHeartRate = saved.measuredMaximumHeartRate
                    if let minutes = saved.recordedRunningMinutes { phone[index].recordedRunningMinutes = minutes }
                    phone[index].healthID = saved.healthID ?? phone[index].healthID
                    phone[index].healthRoutePending = saved.healthRoutePending
                    phone[index].healthExportPending = saved.healthExportPending
                }
                try replace(phone, db, "phoneHistory")
            }
            if var strength {
                try prepare(StrengthWorkoutLog.self, db, "strengthHistory", owner)
                let local = try readRows(StrengthWorkoutLog.self, db, "strengthHistory")
                let byID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
                for index in strength.indices {
                    guard let saved = byID[strength[index].id], saved.startedAt == strength[index].startedAt,
                          saved.healthMetrics.healthKitWorkoutUUID == strength[index].healthMetrics.healthKitWorkoutUUID
                    else { continue }
                    strength[index].healthMetrics = saved.healthMetrics
                }
                try replace(strength, db, "strengthHistory")
            }
        }
        if phone != nil { PhoneWorkoutCompletionJournal.remove(userID: owner) }
        if strength != nil { StrengthWorkoutCompletionJournal.remove(userID: owner) }
    }
}
