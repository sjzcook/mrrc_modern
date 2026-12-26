import Foundation
import SQLite3

/// Device-wide memories. Serialize disk access off the UI and radio control path.
actor MemoryChannelsManager {
    struct MemoryChannel: Identifiable, Equatable, Sendable {
        let id: Int64
        let name: String
        let freq: Int
        let mode: String

        var displayName: String { name.isEmpty ? "M\(id)" : name }
        var freqDisplay: String {
            String(format: "%d.%03d.%03d", freq / 1_000_000, (freq % 1_000_000) / 1000, freq % 1000)
        }
    }

    private let databaseURL: URL?
    private var db: OpaquePointer?

    init(databaseURL: URL? = nil) {
        self.databaseURL = databaseURL
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    private enum StoreError: Error { case open, schema, statement, read, write }

    private func open() throws -> OpaquePointer {
        if let db { return db }
        let url: URL
        if let databaseURL {
            url = databaseURL
        } else {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true)
            url = directory.appendingPathComponent("memories.sqlite3")
        }
        var handle: OpaquePointer?
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw StoreError.open
        }
        let schema = """
        CREATE TABLE IF NOT EXISTS memories (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            freq INTEGER NOT NULL CHECK(freq > 0),
            mode TEXT NOT NULL
        )
        """
        guard sqlite3_exec(handle, schema, nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            throw StoreError.schema
        }
        db = handle
        return handle
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        let handle = try open()
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw StoreError.statement
        }
        return statement
    }

    func load() throws -> [MemoryChannel] {
        let stmt = try prepare("SELECT id, name, freq, mode FROM memories ORDER BY id")
        defer { sqlite3_finalize(stmt) }
        var rows: [MemoryChannel] = []
        while true {
            let result = sqlite3_step(stmt)
            if result == SQLITE_DONE { return rows }
            guard result == SQLITE_ROW, let name = sqlite3_column_text(stmt, 1),
                  let mode = sqlite3_column_text(stmt, 3) else { throw StoreError.read }
            rows.append(MemoryChannel(id: sqlite3_column_int64(stmt, 0), name: String(cString: name),
                                      freq: Int(sqlite3_column_int64(stmt, 2)), mode: String(cString: mode)))
        }
    }

    func save(id: Int64?, name: String, freq: Int, mode: String) throws -> MemoryChannel {
        let sql = id == nil
            ? "INSERT INTO memories (name, freq, mode) VALUES (?, ?, ?)"
            : "UPDATE memories SET name = ?, freq = ?, mode = ? WHERE id = ?"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        // SQLITE_TRANSIENT copies the Swift strings before their temporary C buffers expire.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt, 1, name, -1, transient) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(freq)) == SQLITE_OK,
              sqlite3_bind_text(stmt, 3, mode, -1, transient) == SQLITE_OK else { throw StoreError.write }
        if let id, sqlite3_bind_int64(stmt, 4, id) != SQLITE_OK { throw StoreError.write }
        guard sqlite3_step(stmt) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw StoreError.write }
        return MemoryChannel(id: id ?? sqlite3_last_insert_rowid(db), name: name, freq: freq, mode: mode)
    }

    func delete(id: Int64) throws {
        let stmt = try prepare("DELETE FROM memories WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, id) == SQLITE_OK, sqlite3_step(stmt) == SQLITE_DONE,
              sqlite3_changes(db) == 1 else { throw StoreError.write }
    }
}
