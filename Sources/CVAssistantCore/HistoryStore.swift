import Foundation
import SQLite3

public enum HistoryStoreError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message):
            "打开历史数据库失败：\(message)"
        case .prepareFailed(let message):
            "准备数据库语句失败：\(message)"
        case .stepFailed(let message):
            "执行数据库语句失败：\(message)"
        }
    }
}

public final class HistoryStore: @unchecked Sendable {
    private let db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.cvassistant.history-store")

    public convenience init() throws {
        let url = try Self.defaultStoreURL()
        try self.init(path: url)
    }

    public init(path: URL) throws {
        var connection: OpaquePointer?
        let result = sqlite3_open_v2(
            path.path,
            &connection,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard result == SQLITE_OK else {
            let message = connection.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(connection)
            throw HistoryStoreError.openFailed(message)
        }
        db = connection
        try migrate()
    }

    deinit {
        sqlite3_close(db)
    }

    public static func defaultStoreURL() throws -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("CVAssistant", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("history.sqlite")
    }

    public func addText(
        _ text: String,
        sourceAppName: String?,
        sourceAppBundleID: String?,
        maxItems: Int
    ) throws -> ClipboardItem? {
        try queue.sync {
            let normalized = ClipboardNormalizer.normalizedText(text)
            guard !normalized.isEmpty else { return nil }

            let hash = ClipboardNormalizer.hash(for: normalized)
            if try latestContentHash() == hash {
                return nil
            }

            if let existingID = try existingItemID(for: hash) {
                let promotedAt = Date()
                try execute(
                    """
                    UPDATE clipboard_items
                    SET created_at = ?,
                        source_app_name = ?,
                        source_app_bundle_id = ?
                    WHERE id = ?
                    """,
                    [
                        promotedAt.timeIntervalSince1970,
                        sourceAppName,
                        sourceAppBundleID,
                        existingID
                    ]
                )
                try trim(to: maxItems)
                return try item(id: existingID)
            }

            let item = ClipboardItem(
                contentType: ClipboardNormalizer.contentType(for: normalized),
                previewText: ClipboardNormalizer.preview(for: normalized),
                fullText: normalized,
                sourceAppName: sourceAppName,
                sourceAppBundleID: sourceAppBundleID,
                contentHash: hash
            )

            try execute(
                """
                INSERT INTO clipboard_items (
                  id, content_type, preview_text, full_text, source_app_name,
                  source_app_bundle_id, content_hash, created_at, use_count,
                  is_favorite, is_pinned
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [
                    item.id,
                    item.contentType.rawValue,
                    item.previewText,
                    item.fullText,
                    sourceAppName,
                    sourceAppBundleID,
                    item.contentHash,
                    item.createdAt.timeIntervalSince1970,
                    item.useCount,
                    item.isFavorite ? 1 : 0,
                    item.isPinned ? 1 : 0
                ]
            )
            try trim(to: maxItems)
            return item
        }
    }

    public func query(
        searchText: String? = nil,
        favoritesOnly: Bool = false,
        limit: Int = 500
    ) throws -> [ClipboardItem] {
        try queue.sync {
            let trimmed = searchText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                let favoriteFilter = favoritesOnly ? "WHERE is_favorite = 1" : ""
                return try fetch(
                    """
                    SELECT id, content_type, preview_text, full_text, source_app_name,
                           source_app_bundle_id, content_hash, created_at, use_count,
                           is_favorite, is_pinned
                    FROM clipboard_items
                    \(favoriteFilter)
                    ORDER BY is_pinned DESC, created_at DESC
                    LIMIT ?
                    """,
                    [limit]
                )
            }

            let pattern = "%\(trimmed)%"
            let favoriteFilter = favoritesOnly ? "AND is_favorite = 1" : ""
            return try fetch(
                """
                SELECT id, content_type, preview_text, full_text, source_app_name,
                       source_app_bundle_id, content_hash, created_at, use_count,
                       is_favorite, is_pinned
                FROM clipboard_items
                WHERE (
                    preview_text LIKE ? ESCAPE '\\'
                    OR full_text LIKE ? ESCAPE '\\'
                    OR source_app_name LIKE ? ESCAPE '\\'
                )
                \(favoriteFilter)
                ORDER BY is_pinned DESC, created_at DESC
                LIMIT ?
                """,
                [pattern, pattern, pattern, limit]
            )
        }
    }

    public func deleteItem(id: String) throws {
        try queue.sync {
            try execute("DELETE FROM clipboard_items WHERE id = ?", [id])
        }
    }

    public func restoreItem(_ item: ClipboardItem) throws {
        try queue.sync {
            try execute(
                """
                INSERT OR REPLACE INTO clipboard_items (
                  id, content_type, preview_text, full_text, source_app_name,
                  source_app_bundle_id, content_hash, created_at, use_count,
                  is_favorite, is_pinned
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [
                    item.id,
                    item.contentType.rawValue,
                    item.previewText,
                    item.fullText,
                    item.sourceAppName,
                    item.sourceAppBundleID,
                    item.contentHash,
                    item.createdAt.timeIntervalSince1970,
                    item.useCount,
                    item.isFavorite ? 1 : 0,
                    item.isPinned ? 1 : 0
                ]
            )
        }
    }

    public func clearAll() throws {
        try queue.sync {
            try execute("DELETE FROM clipboard_items", [])
        }
    }

    public func setFavorite(id: String, isFavorite: Bool) throws {
        try queue.sync {
            try execute(
                "UPDATE clipboard_items SET is_favorite = ? WHERE id = ?",
                [isFavorite ? 1 : 0, id]
            )
        }
    }

    public func incrementUseCount(id: String) throws {
        try queue.sync {
            try execute("UPDATE clipboard_items SET use_count = use_count + 1 WHERE id = ?", [id])
        }
    }

    public func count() throws -> Int {
        try queue.sync {
            var statement: OpaquePointer?
            try prepare("SELECT COUNT(*) FROM clipboard_items", &statement)
            defer { sqlite3_finalize(statement) }
            guard sqlite3_step(statement) == SQLITE_ROW else {
                return 0
            }
            return Int(sqlite3_column_int(statement, 0))
        }
    }

    private func migrate() throws {
        try execute(
            """
            CREATE TABLE IF NOT EXISTS clipboard_items (
              id TEXT PRIMARY KEY,
              content_type TEXT NOT NULL,
              preview_text TEXT NOT NULL,
              full_text TEXT NOT NULL,
              source_app_name TEXT,
              source_app_bundle_id TEXT,
              content_hash TEXT NOT NULL,
              created_at REAL NOT NULL,
              use_count INTEGER NOT NULL DEFAULT 0,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              is_pinned INTEGER NOT NULL DEFAULT 0
            );
            """,
            []
        )
        try execute(
            "CREATE INDEX IF NOT EXISTS idx_clipboard_items_created_at ON clipboard_items(created_at DESC)",
            []
        )
        try execute(
            "CREATE INDEX IF NOT EXISTS idx_clipboard_items_hash ON clipboard_items(content_hash)",
            []
        )
    }

    private func trim(to maxItems: Int) throws {
        let maxItems = AppSettings.clampedHistoryLimit(maxItems)
        try execute(
            """
            DELETE FROM clipboard_items
            WHERE id IN (
              SELECT id FROM clipboard_items
              WHERE is_pinned = 0 AND is_favorite = 0
              ORDER BY created_at DESC
              LIMIT -1 OFFSET ?
            )
            """,
            [maxItems]
        )
    }

    private func latestContentHash() throws -> String? {
        var statement: OpaquePointer?
        try prepare(
            "SELECT content_hash FROM clipboard_items ORDER BY created_at DESC LIMIT 1",
            &statement
        )
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let cString = sqlite3_column_text(statement, 0)
        else {
            return nil
        }
        return String(cString: cString)
    }

    private func existingItemID(for contentHash: String) throws -> String? {
        var statement: OpaquePointer?
        try prepare(
            "SELECT id FROM clipboard_items WHERE content_hash = ? ORDER BY created_at DESC LIMIT 1",
            &statement
        )
        defer { sqlite3_finalize(statement) }
        try bind([contentHash], to: statement)
        guard sqlite3_step(statement) == SQLITE_ROW,
              let cString = sqlite3_column_text(statement, 0)
        else {
            return nil
        }
        return String(cString: cString)
    }

    private func item(id: String) throws -> ClipboardItem? {
        try fetch(
            """
            SELECT id, content_type, preview_text, full_text, source_app_name,
                   source_app_bundle_id, content_hash, created_at, use_count,
                   is_favorite, is_pinned
            FROM clipboard_items
            WHERE id = ?
            LIMIT 1
            """,
            [id]
        ).first
    }

    private func fetch(_ sql: String, _ values: [Any?]) throws -> [ClipboardItem] {
        var statement: OpaquePointer?
        try prepare(sql, &statement)
        defer { sqlite3_finalize(statement) }
        try bind(values, to: statement)

        var items: [ClipboardItem] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            items.append(ClipboardItem(
                id: columnString(statement, 0) ?? UUID().uuidString,
                contentType: ClipboardContentType(rawValue: columnString(statement, 1) ?? "") ?? .plainText,
                previewText: columnString(statement, 2) ?? "",
                fullText: columnString(statement, 3) ?? "",
                sourceAppName: columnString(statement, 4),
                sourceAppBundleID: columnString(statement, 5),
                contentHash: columnString(statement, 6) ?? "",
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 7)),
                useCount: Int(sqlite3_column_int(statement, 8)),
                isFavorite: sqlite3_column_int(statement, 9) == 1,
                isPinned: sqlite3_column_int(statement, 10) == 1
            ))
        }
        return items
    }

    private func execute(_ sql: String, _ values: [Any?]) throws {
        var statement: OpaquePointer?
        try prepare(sql, &statement)
        defer { sqlite3_finalize(statement) }
        try bind(values, to: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw HistoryStoreError.stepFailed(lastErrorMessage)
        }
    }

    private func prepare(_ sql: String, _ statement: inout OpaquePointer?) throws {
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw HistoryStoreError.prepareFailed(lastErrorMessage)
        }
    }

    private func bind(_ values: [Any?], to statement: OpaquePointer?) throws {
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case nil:
                sqlite3_bind_null(statement, position)
            case let value as String:
                sqlite3_bind_text(statement, position, value, -1, transientDestructor)
            case let value as Int:
                sqlite3_bind_int(statement, position, Int32(value))
            case let value as Double:
                sqlite3_bind_double(statement, position, value)
            default:
                throw HistoryStoreError.prepareFailed("unsupported bind value at \(position)")
            }
        }
    }

    private var lastErrorMessage: String {
        db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
    }

    private var transientDestructor: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private func columnString(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard let cString = sqlite3_column_text(statement, index) else {
            return nil
        }
        return String(cString: cString)
    }
}
