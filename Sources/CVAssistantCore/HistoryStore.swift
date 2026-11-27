import Foundation
import SQLite3

public enum HistoryStoreError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case invalidGroupName
    case groupNotFound

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message):
            "打开历史数据库失败：\(message)"
        case .prepareFailed(let message):
            "准备数据库语句失败：\(message)"
        case .stepFailed(let message):
            "执行数据库语句失败：\(message)"
        case .invalidGroupName:
            "分组名称不能为空。"
        case .groupNotFound:
            "分组不存在或已被删除。"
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
        let normalized = ClipboardNormalizer.normalizedText(text)
        guard !normalized.isEmpty else { return nil }

        return try addItem(
            contentType: ClipboardNormalizer.contentType(for: normalized),
            previewText: ClipboardNormalizer.preview(for: normalized),
            fullText: normalized,
            metadataJSON: nil,
            thumbnailPath: nil,
            contentHash: ClipboardNormalizer.hash(for: normalized),
            sourceAppName: sourceAppName,
            sourceAppBundleID: sourceAppBundleID,
            maxItems: maxItems
        )
    }

    public func addFileURLs(
        _ urls: [URL],
        sourceAppName: String?,
        sourceAppBundleID: String?,
        maxItems: Int
    ) throws -> ClipboardItem? {
        let paths = urls
            .filter(\.isFileURL)
            .map { $0.standardizedFileURL.path }
        guard !paths.isEmpty else { return nil }

        let metadata = ClipboardFileMetadata(paths: paths)
        let preview = Self.filePreview(for: paths)
        let fullText = paths.joined(separator: "\n")
        let hash = ClipboardNormalizer.hash(forFilePaths: paths)

        return try addItem(
            contentType: .file,
            previewText: preview,
            fullText: fullText,
            metadataJSON: ClipboardMetadataCodec.encode(metadata),
            thumbnailPath: nil,
            contentHash: hash,
            sourceAppName: sourceAppName,
            sourceAppBundleID: sourceAppBundleID,
            maxItems: maxItems
        )
    }

    public func addImage(
        metadata: ClipboardImageMetadata,
        thumbnailPath: String?,
        contentHash: String,
        sourceAppName: String?,
        sourceAppBundleID: String?,
        maxItems: Int
    ) throws -> ClipboardItem? {
        let sizeText = "\(metadata.width) × \(metadata.height)"
        let preview = metadata.width > 0 && metadata.height > 0 ? "图片 \(sizeText)" : "图片"

        return try addItem(
            contentType: .image,
            previewText: preview,
            fullText: metadata.imagePath,
            metadataJSON: ClipboardMetadataCodec.encode(metadata),
            thumbnailPath: thumbnailPath,
            contentHash: contentHash,
            sourceAppName: sourceAppName,
            sourceAppBundleID: sourceAppBundleID,
            maxItems: maxItems
        )
    }

    private func addItem(
        contentType: ClipboardContentType,
        previewText: String,
        fullText: String,
        metadataJSON: String?,
        thumbnailPath: String?,
        contentHash: String,
        sourceAppName: String?,
        sourceAppBundleID: String?,
        maxItems: Int
    ) throws -> ClipboardItem? {
        try queue.sync {
            if try latestContentHash() == contentHash {
                return nil
            }

            if let existingID = try existingItemID(for: contentHash) {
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
                contentType: contentType,
                previewText: previewText,
                fullText: fullText,
                metadataJSON: metadataJSON,
                thumbnailPath: thumbnailPath,
                sourceAppName: sourceAppName,
                sourceAppBundleID: sourceAppBundleID,
                contentHash: contentHash
            )

            try execute(
                """
                INSERT INTO clipboard_items (
                  id, content_type, preview_text, full_text, source_app_name,
                  source_app_bundle_id, content_hash, created_at, use_count,
                  is_favorite, is_pinned, metadata_json, thumbnail_path, favorite_order, favorite_group_id
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                    item.isPinned ? 1 : 0,
                    item.metadataJSON,
                    item.thumbnailPath,
                    item.favoriteOrder,
                    item.favoriteGroupID
                ]
            )
            try trim(to: maxItems)
            return item
        }
    }

    public func query(
        searchText: String? = nil,
        favoritesOnly: Bool = false,
        favoriteGroup: FavoriteGroupFilter = .all,
        limit: Int = 500
    ) throws -> [ClipboardItem] {
        try queue.sync {
            let trimmed = searchText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let order = favoritesOnly
                ? "is_pinned DESC, favorite_order DESC, created_at DESC"
                : "is_pinned DESC, created_at DESC"
            var conditions: [String] = []
            var groupValues: [Any?] = []
            if favoritesOnly {
                conditions.append("is_favorite = 1")
                switch favoriteGroup {
                case .all:
                    break
                case .ungrouped:
                    conditions.append("favorite_group_id IS NULL")
                case .group(let id):
                    conditions.append("favorite_group_id = ?")
                    groupValues.append(id)
                }
            }
            if trimmed.isEmpty {
                let favoriteFilter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
                return try fetch(
                    """
                    SELECT id, content_type, preview_text, full_text, source_app_name,
                           source_app_bundle_id, content_hash, created_at, use_count,
                           is_favorite, is_pinned, metadata_json, thumbnail_path, favorite_order, favorite_group_id
                    FROM clipboard_items
                    \(favoriteFilter)
                    ORDER BY \(order)
                    LIMIT ?
                    """,
                    groupValues + [limit]
                )
            }

            let pattern = "%\(trimmed)%"
            let favoriteFilter = conditions.isEmpty ? "" : "AND " + conditions.joined(separator: " AND ")
            return try fetch(
                """
                SELECT id, content_type, preview_text, full_text, source_app_name,
                       source_app_bundle_id, content_hash, created_at, use_count,
                       is_favorite, is_pinned, metadata_json, thumbnail_path, favorite_order, favorite_group_id
                FROM clipboard_items
                WHERE (
                    preview_text LIKE ? ESCAPE '\\'
                    OR full_text LIKE ? ESCAPE '\\'
                    OR source_app_name LIKE ? ESCAPE '\\'
                )
                \(favoriteFilter)
                ORDER BY \(order)
                LIMIT ?
                """,
                [pattern, pattern, pattern] + groupValues + [limit]
            )
        }
    }

    public func deleteItem(id: String, preserveResources: Bool = false) throws {
        try queue.sync {
            let deletedItem = try item(id: id)
            try execute("DELETE FROM clipboard_items WHERE id = ?", [id])
            if !preserveResources, let deletedItem {
                purgeResources(for: deletedItem)
            }
        }
    }

    public func restoreItem(_ item: ClipboardItem) throws {
        try queue.sync {
            try execute(
                """
                INSERT OR REPLACE INTO clipboard_items (
                  id, content_type, preview_text, full_text, source_app_name,
                  source_app_bundle_id, content_hash, created_at, use_count,
                  is_favorite, is_pinned, metadata_json, thumbnail_path, favorite_order, favorite_group_id
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                    item.isPinned ? 1 : 0,
                    item.metadataJSON,
                    item.thumbnailPath,
                    item.favoriteOrder,
                    item.favoriteGroupID
                ]
            )
        }
    }

    public func clearAll() throws {
        try queue.sync {
            let items = try fetch(Self.baseSelectSQL, [])
            try execute("DELETE FROM clipboard_items", [])
            items.forEach { purgeResources(for: $0) }
        }
    }

    public func purgeResources(for item: ClipboardItem) {
        guard item.contentType == .image else { return }

        let metadata = ClipboardMetadataCodec.decode(ClipboardImageMetadata.self, from: item.metadataJSON)
        let paths = [metadata?.imagePath, item.thumbnailPath].compactMap(\.self)
        paths.forEach { path in
            guard Self.isManagedResourcePath(path) else { return }
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    public func setFavorite(id: String, isFavorite: Bool) throws {
        try queue.sync {
            if isFavorite {
                try execute(
                    """
                    UPDATE clipboard_items
                    SET is_favorite = 1,
                        favorite_order = (
                          SELECT COALESCE(MAX(favorite_order), 0) + 1
                          FROM clipboard_items
                          WHERE is_favorite = 1 AND is_pinned = 0
                        )
                    WHERE id = ?
                    """,
                    [id]
                )
            } else {
                try execute(
                    "UPDATE clipboard_items SET is_favorite = 0, is_pinned = 0, favorite_order = 0, favorite_group_id = NULL WHERE id = ?",
                    [id]
                )
            }
        }
    }

    public func setPinned(id: String, isPinned: Bool) throws {
        try queue.sync {
            try execute(
                """
                UPDATE clipboard_items
                SET is_favorite = 1,
                    is_pinned = ?,
                    favorite_order = (
                      SELECT COALESCE(MAX(favorite_order), 0) + 1
                      FROM clipboard_items
                      WHERE is_favorite = 1 AND is_pinned = ?
                    )
                WHERE id = ?
                """,
                [isPinned ? 1 : 0, isPinned ? 1 : 0, id]
            )
        }
    }

    public func reorderFavorites(ids: [String]) throws {
        try queue.sync {
            // 只重排传入的这些收藏：复用它们原有的排序值，不影响其它分组里收藏的相对顺序。
            let slots = try favoriteOrders(ids: ids).sorted(by: >)
            try execute("BEGIN IMMEDIATE", [])
            do {
                for (index, id) in ids.enumerated() {
                    let slot = slots.count == ids.count ? slots[index] : ids.count - index
                    try execute(
                        "UPDATE clipboard_items SET favorite_order = ? WHERE id = ? AND is_favorite = 1",
                        [slot, id]
                    )
                }
                try execute("COMMIT", [])
            } catch {
                try? execute("ROLLBACK", [])
                throw error
            }
        }
    }

    // MARK: - Favorite groups

    public func favoriteGroups() throws -> [FavoriteGroup] {
        try queue.sync { try fetchGroups() }
    }

    @discardableResult
    public func createFavoriteGroup(name: String) throws -> FavoriteGroup {
        guard let name = FavoriteGroup.normalizedName(name) else { throw HistoryStoreError.invalidGroupName }
        return try queue.sync {
            let nextOrder = (try fetchGroups().map(\.sortOrder).max() ?? 0) + 1
            let group = FavoriteGroup(name: name, sortOrder: nextOrder)
            try execute(
                "INSERT INTO favorite_groups (id, name, sort_order, created_at) VALUES (?, ?, ?, ?)",
                [group.id, group.name, group.sortOrder, Date().timeIntervalSince1970]
            )
            return group
        }
    }

    public func renameFavoriteGroup(id: String, name: String) throws {
        guard let name = FavoriteGroup.normalizedName(name) else { throw HistoryStoreError.invalidGroupName }
        try queue.sync {
            try execute("UPDATE favorite_groups SET name = ? WHERE id = ?", [name, id])
        }
    }

    /// 删除分组；组内收藏保留，变为未分组。
    public func deleteFavoriteGroup(id: String) throws {
        try queue.sync {
            try execute("BEGIN IMMEDIATE", [])
            do {
                try execute("UPDATE clipboard_items SET favorite_group_id = NULL WHERE favorite_group_id = ?", [id])
                try execute("DELETE FROM favorite_groups WHERE id = ?", [id])
                try execute("COMMIT", [])
            } catch {
                try? execute("ROLLBACK", [])
                throw error
            }
        }
    }

    /// 把条目移到分组（nil 为未分组）。未收藏的条目会同时被收藏，并排到最前面。
    public func moveToFavoriteGroup(id: String, groupID: String?) throws {
        try queue.sync {
            if let groupID, try !fetchGroups().contains(where: { $0.id == groupID }) {
                throw HistoryStoreError.groupNotFound
            }
            try execute(
                """
                UPDATE clipboard_items
                SET is_favorite = 1,
                    favorite_group_id = ?,
                    favorite_order = (
                      SELECT COALESCE(MAX(favorite_order), 0) + 1
                      FROM clipboard_items
                      WHERE is_favorite = 1
                    )
                WHERE id = ?
                """,
                [groupID, id]
            )
        }
    }

    private func fetchGroups() throws -> [FavoriteGroup] {
        var statement: OpaquePointer?
        try prepare("SELECT id, name, sort_order FROM favorite_groups ORDER BY sort_order ASC, created_at ASC", &statement)
        defer { sqlite3_finalize(statement) }
        var groups: [FavoriteGroup] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = columnString(statement, 0), let name = columnString(statement, 1) else { continue }
            groups.append(FavoriteGroup(id: id, name: name, sortOrder: Int(sqlite3_column_int(statement, 2))))
        }
        return groups
    }

    private func favoriteOrders(ids: [String]) throws -> [Int] {
        guard !ids.isEmpty else { return [] }
        var statement: OpaquePointer?
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        try prepare(
            "SELECT favorite_order FROM clipboard_items WHERE is_favorite = 1 AND id IN (\(placeholders))",
            &statement
        )
        defer { sqlite3_finalize(statement) }
        try bind(ids, to: statement)
        var orders: [Int] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            orders.append(Int(sqlite3_column_int(statement, 0)))
        }
        return orders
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
              is_pinned INTEGER NOT NULL DEFAULT 0,
              metadata_json TEXT,
              thumbnail_path TEXT,
              favorite_order INTEGER NOT NULL DEFAULT 0
            );
            """,
            []
        )
        try addColumnIfMissing(name: "metadata_json", definition: "metadata_json TEXT")
        try addColumnIfMissing(name: "thumbnail_path", definition: "thumbnail_path TEXT")
        try addColumnIfMissing(name: "favorite_order", definition: "favorite_order INTEGER NOT NULL DEFAULT 0")
        try addColumnIfMissing(name: "favorite_group_id", definition: "favorite_group_id TEXT")
        try execute(
            """
            CREATE TABLE IF NOT EXISTS favorite_groups (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              sort_order INTEGER NOT NULL DEFAULT 0,
              created_at REAL NOT NULL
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
        let itemsToRemove = try fetch(
            """
            \(Self.baseSelectSQL)
            WHERE id IN (
              SELECT id FROM clipboard_items
              WHERE is_pinned = 0 AND is_favorite = 0
              ORDER BY created_at DESC
              LIMIT -1 OFFSET ?
            )
            """,
            [maxItems]
        )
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
        itemsToRemove.forEach { purgeResources(for: $0) }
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
            \(Self.baseSelectSQL)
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
                metadataJSON: columnString(statement, 11),
                thumbnailPath: columnString(statement, 12),
                sourceAppName: columnString(statement, 4),
                sourceAppBundleID: columnString(statement, 5),
                contentHash: columnString(statement, 6) ?? "",
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 7)),
                useCount: Int(sqlite3_column_int(statement, 8)),
                isFavorite: sqlite3_column_int(statement, 9) == 1,
                isPinned: sqlite3_column_int(statement, 10) == 1,
                favoriteOrder: Int(sqlite3_column_int(statement, 13)),
                favoriteGroupID: columnString(statement, 14)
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

    private static let baseSelectSQL = """
    SELECT id, content_type, preview_text, full_text, source_app_name,
           source_app_bundle_id, content_hash, created_at, use_count,
           is_favorite, is_pinned, metadata_json, thumbnail_path, favorite_order, favorite_group_id
    FROM clipboard_items
    """

    private func addColumnIfMissing(name: String, definition: String) throws {
        var statement: OpaquePointer?
        try prepare("PRAGMA table_info(clipboard_items)", &statement)

        var exists = false
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let columnName = columnString(statement, 1) else { continue }
            if columnName == name {
                exists = true
                break
            }
        }
        sqlite3_finalize(statement)

        if !exists {
            try execute("ALTER TABLE clipboard_items ADD COLUMN \(definition)", [])
        }
    }

    private static func filePreview(for paths: [String]) -> String {
        guard let first = paths.first else { return "文件" }
        let firstName = URL(fileURLWithPath: first).lastPathComponent
        if paths.count == 1 {
            return "\(firstName)\n\(first)"
        }
        return "\(firstName) 等 \(paths.count) 个文件\n\(first)"
    }

    private static func isManagedResourcePath(_ path: String) -> Bool {
        let managedDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CVAssistant", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .standardizedFileURL
            .path
        let standardizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        return standardizedPath.hasPrefix(managedDirectory + "/")
    }
}
