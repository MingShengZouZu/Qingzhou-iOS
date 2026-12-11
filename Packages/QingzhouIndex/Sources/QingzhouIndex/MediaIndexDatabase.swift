import Foundation
import SQLite3
import QingzhouCore

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Native SQLite + FTS5 (`unicode61`) database 1:1 aligned with Android `MediaIndexDatabase.kt`.
public final class MediaIndexDatabase: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.qingzhou.media.index.db", qos: .userInitiated)
    private var fts5Available = false

    public init(databaseURL: URL) {
        queue.sync {
            let dir = databaseURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if sqlite3_open_v2(
                databaseURL.path,
                &db,
                SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
                nil
            ) == SQLITE_OK {
                exec("PRAGMA journal_mode=WAL;")
                exec("PRAGMA synchronous=NORMAL;")
                createTables()
            }
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func createTables() {
        exec("""
        CREATE TABLE IF NOT EXISTS recent_files (
            id TEXT PRIMARY KEY NOT NULL,
            server_id TEXT NOT NULL,
            server_name TEXT NOT NULL,
            share_name TEXT NOT NULL,
            path TEXT NOT NULL,
            name TEXT NOT NULL,
            size INTEGER NOT NULL,
            last_modified INTEGER NOT NULL,
            visited_at INTEGER NOT NULL
        );
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_recent_visited ON recent_files(visited_at DESC);")

        exec("""
        CREATE TABLE IF NOT EXISTS media_index (
            id TEXT PRIMARY KEY NOT NULL,
            server_id TEXT NOT NULL,
            server_name TEXT NOT NULL,
            share_name TEXT NOT NULL,
            path TEXT NOT NULL,
            name TEXT NOT NULL,
            size INTEGER NOT NULL,
            last_modified INTEGER NOT NULL,
            visited_at INTEGER NOT NULL
        );
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_media_server ON media_index(server_id);")
        exec("CREATE INDEX IF NOT EXISTS idx_media_modified ON media_index(last_modified DESC, visited_at DESC);")

        fts5Available = exec("""
        CREATE VIRTUAL TABLE IF NOT EXISTS media_index_fts USING fts5(
            id UNINDEXED,
            name,
            path,
            server_name,
            share_name,
            tokenize = 'unicode61'
        );
        """)
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    public func upsertRecent(_ record: IndexedFileRecord) {
        queue.sync {
            guard let db else { return }
            let sql = """
            INSERT OR REPLACE INTO recent_files
            (id, server_id, server_name, share_name, path, name, size, last_modified, visited_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            bindRecord(stmt, record)
            sqlite3_step(stmt)
            // Keep most recent 100 entries
            exec("DELETE FROM recent_files WHERE id NOT IN (SELECT id FROM recent_files ORDER BY visited_at DESC LIMIT 100);")
        }
    }

    public func upsertIndexedBatch(_ records: [IndexedFileRecord]) {
        guard !records.isEmpty else { return }
        queue.sync {
            guard let db else { return }
            exec("BEGIN IMMEDIATE TRANSACTION;")

            let upsertSql = """
            INSERT OR REPLACE INTO media_index
            (id, server_id, server_name, share_name, path, name, size, last_modified, visited_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            let deleteFtsSql = "DELETE FROM media_index_fts WHERE id = ?;"
            let insertFtsSql = """
            INSERT INTO media_index_fts (id, name, path, server_name, share_name)
            VALUES (?, ?, ?, ?, ?);
            """

            var upsertStmt: OpaquePointer?
            var delFtsStmt: OpaquePointer?
            var insFtsStmt: OpaquePointer?

            sqlite3_prepare_v2(db, upsertSql, -1, &upsertStmt, nil)
            if fts5Available {
                sqlite3_prepare_v2(db, deleteFtsSql, -1, &delFtsStmt, nil)
                sqlite3_prepare_v2(db, insertFtsSql, -1, &insFtsStmt, nil)
            }

            defer {
                sqlite3_finalize(upsertStmt)
                sqlite3_finalize(delFtsStmt)
                sqlite3_finalize(insFtsStmt)
                exec("COMMIT;")
            }

            for record in records {
                if let upsertStmt {
                    sqlite3_reset(upsertStmt)
                    bindRecord(upsertStmt, record)
                    sqlite3_step(upsertStmt)
                }
                if fts5Available, let delFtsStmt, let insFtsStmt {
                    sqlite3_reset(delFtsStmt)
                    sqlite3_bind_text(delFtsStmt, 1, record.id, -1, SQLITE_TRANSIENT)
                    sqlite3_step(delFtsStmt)

                    sqlite3_reset(insFtsStmt)
                    sqlite3_bind_text(insFtsStmt, 1, record.id, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(insFtsStmt, 2, record.name, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(insFtsStmt, 3, record.path, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(insFtsStmt, 4, record.serverName, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(insFtsStmt, 5, record.shareName, -1, SQLITE_TRANSIENT)
                    sqlite3_step(insFtsStmt)
                }
            }
        }
    }

    public func loadRecent(limit: Int = 30) -> [IndexedFileRecord] {
        queue.sync {
            queryRecords(
                sql: "SELECT id, server_id, server_name, share_name, path, name, size, last_modified, visited_at FROM recent_files ORDER BY visited_at DESC LIMIT ?;",
                bind: { stmt in sqlite3_bind_int(stmt, 1, Int32(limit)) }
            )
        }
    }

    public func loadIndexed(limit: Int = 5000) -> [IndexedFileRecord] {
        queue.sync {
            queryRecords(
                sql: "SELECT id, server_id, server_name, share_name, path, name, size, last_modified, visited_at FROM media_index ORDER BY last_modified DESC, visited_at DESC LIMIT ?;",
                bind: { stmt in sqlite3_bind_int(stmt, 1, Int32(limit)) }
            )
        }
    }

    public func search(query: String, limit: Int = 100) -> [IndexedFileRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        return queue.sync {
            var results: [IndexedFileRecord] = []
            if fts5Available, let ftsExpr = buildFtsQuery(trimmed) {
                let ftsSql = """
                SELECT m.id, m.server_id, m.server_name, m.share_name, m.path, m.name, m.size, m.last_modified, m.visited_at
                FROM media_index_fts f
                JOIN media_index m ON m.id = f.id
                WHERE media_index_fts MATCH ?
                ORDER BY bm25(media_index_fts), m.last_modified DESC
                LIMIT ?;
                """
                results = queryRecords(sql: ftsSql) { stmt in
                    sqlite3_bind_text(stmt, 1, ftsExpr, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 2, Int32(limit))
                }
            }

            if results.isEmpty {
                let pattern = "%\(trimmed)%"
                let likeSql = """
                SELECT id, server_id, server_name, share_name, path, name, size, last_modified, visited_at
                FROM media_index
                WHERE name LIKE ? OR path LIKE ?
                ORDER BY last_modified DESC
                LIMIT ?;
                """
                results = queryRecords(sql: likeSql) { stmt in
                    sqlite3_bind_text(stmt, 1, pattern, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 2, pattern, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 3, Int32(limit))
                }
            }
            return results
        }
    }

    public func deleteAll() {
        queue.sync {
            exec("DELETE FROM media_index_fts;")
            exec("DELETE FROM media_index;")
            exec("DELETE FROM recent_files;")
        }
    }

    public func deleteAllForServer(serverId: String) {
        queue.sync {
            guard let db else { return }
            let deleteFts = "DELETE FROM media_index_fts WHERE id IN (SELECT id FROM media_index WHERE server_id = ?);"
            let deleteMedia = "DELETE FROM media_index WHERE server_id = ?;"
            let deleteRecent = "DELETE FROM recent_files WHERE server_id = ?;"
            for sql in [deleteFts, deleteMedia, deleteRecent] {
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                    sqlite3_bind_text(stmt, 1, serverId, -1, SQLITE_TRANSIENT)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }
        }
    }

    private func buildFtsQuery(_ raw: String) -> String? {
        let tokens = raw
            .split(whereSeparator: { $0.isWhitespace })
            .map { token in
                let escaped = String(token).replacingOccurrences(of: "\"", with: "")
                return escaped.isEmpty ? "" : "\"\(escaped)\"*"
            }
            .filter { !$0.isEmpty }
        return tokens.isEmpty ? nil : tokens.joined(separator: " AND ")
    }

    private func bindRecord(_ stmt: OpaquePointer?, _ record: IndexedFileRecord) {
        sqlite3_bind_text(stmt, 1, record.id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, record.serverId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 3, record.serverName, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 4, record.shareName, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 5, record.path, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 6, record.name, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 7, record.size)
        sqlite3_bind_int64(stmt, 8, record.lastModifiedMillis)
        sqlite3_bind_int64(stmt, 9, record.visitedAtMillis)
    }

    private func queryRecords(sql: String, bind: (OpaquePointer?) -> Void) -> [IndexedFileRecord] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)

        var output: [IndexedFileRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let serverId = columnString(stmt, 1)
            let serverName = columnString(stmt, 2)
            let shareName = columnString(stmt, 3)
            let path = columnString(stmt, 4)
            let name = columnString(stmt, 5)
            let size = sqlite3_column_int64(stmt, 6)
            let lastMod = sqlite3_column_int64(stmt, 7)
            let visitedAt = sqlite3_column_int64(stmt, 8)
            output.append(
                IndexedFileRecord(
                    serverId: serverId,
                    serverName: serverName,
                    shareName: shareName,
                    path: path,
                    name: name,
                    size: size,
                    lastModifiedMillis: lastMod,
                    visitedAtMillis: visitedAt
                )
            )
        }
        return output
    }

    private func columnString(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }
}
