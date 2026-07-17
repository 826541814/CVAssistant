import Foundation
import SQLite3
import Testing
@testable import CVAssistantCore

@Test func normalizerDetectsURLAndHashesNormalizedText() {
    let text = " https://example.com/path \n"
    #expect(ClipboardNormalizer.contentType(for: text) == .url)
    #expect(ClipboardNormalizer.hash(for: text) == ClipboardNormalizer.hash(for: "https://example.com/path"))
}

@Test func linkExtractorFindsHTTPLinksInsideText() {
    let text = "请看 https://example.com/a?b=1 和 http://jushuitan.com/path，重复 https://example.com/a?b=1"
    let links = ClipboardLinkExtractor.links(in: text)

    #expect(links.map(\.absoluteString) == [
        "https://example.com/a?b=1",
        "http://jushuitan.com/path"
    ])
}

@Test func previewUsesAtMostThreeLines() {
    let preview = ClipboardNormalizer.preview(for: "第一行\n第二行\n第三行\n第四行")
    #expect(preview == "第一行\n第二行\n第三行...")
}

@Test func settingsClampHistoryLimit() {
    #expect(AppSettings.clampedHistoryLimit(1) == 20)
    #expect(AppSettings.clampedHistoryLimit(500) == 500)
    #expect(AppSettings.clampedHistoryLimit(999_999) == 5_000)
}

@Test func settingsDefaultHotKeyUsesCommandShiftC() {
    let suiteName = "CVAssistantTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let settings = AppSettings(defaults: defaults)
    #expect(settings.hotKeyCode == 8)
    #expect(settings.hotKeyModifiers == 768)
}

@Test func settingsMigratesOnlyOldDefaultHotKey() {
    let oldSuiteName = "CVAssistantTests-\(UUID().uuidString)"
    let oldDefaults = UserDefaults(suiteName: oldSuiteName)!
    defer { oldDefaults.removePersistentDomain(forName: oldSuiteName) }
    oldDefaults.set(9, forKey: "hotKeyCode")
    oldDefaults.set(2_304, forKey: "hotKeyModifiers")
    let migratedSettings = AppSettings(defaults: oldDefaults)
    #expect(migratedSettings.hotKeyCode == 8)
    #expect(migratedSettings.hotKeyModifiers == 768)

    let customSuiteName = "CVAssistantTests-\(UUID().uuidString)"
    let customDefaults = UserDefaults(suiteName: customSuiteName)!
    defer { customDefaults.removePersistentDomain(forName: customSuiteName) }
    customDefaults.set(0, forKey: "hotKeyCode")
    customDefaults.set(1_280, forKey: "hotKeyModifiers")
    let customSettings = AppSettings(defaults: customDefaults)
    #expect(customSettings.hotKeyCode == 0)
    #expect(customSettings.hotKeyModifiers == 1_280)
}

@Test func storeDeduplicatesConsecutiveItemsAndSearches() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let first = try store.addText("你好，CVAssistant", sourceAppName: "Tests", sourceAppBundleID: "tests", maxItems: 20)
    let duplicate = try store.addText("你好，CVAssistant", sourceAppName: "Tests", sourceAppBundleID: "tests", maxItems: 20)
    let second = try store.addText("https://example.com", sourceAppName: "Safari", sourceAppBundleID: "safari", maxItems: 20)

    #expect(first != nil)
    #expect(duplicate == nil)
    #expect(second?.contentType == .url)
    #expect(try store.count() == 2)
    #expect(try store.query(searchText: "你好").count == 1)
    #expect(try store.query(searchText: "Safari").count == 1)
}

@Test func storeTrimsOldItems() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    for index in 0..<30 {
        _ = try store.addText("item-\(index)", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20)
    }

    #expect(try store.count() == 20)
    #expect(try store.query(searchText: "item-0").isEmpty)
}

@Test func storeCanQueryFavoritesOnly() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let normal = try #require(try store.addText("普通内容", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20))
    let favorite = try #require(try store.addText("收藏内容", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20))
    try store.setFavorite(id: favorite.id, isFavorite: true)

    let favorites = try store.query(favoritesOnly: true)
    #expect(favorites.map(\.id) == [favorite.id])
    #expect(!favorites.map(\.id).contains(normal.id))
}

@Test func storeOrdersAndPinsFavorites() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let first = try #require(try store.addText("第一条", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20))
    let second = try #require(try store.addText("第二条", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20))
    let third = try #require(try store.addText("第三条", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20))
    try store.setFavorite(id: first.id, isFavorite: true)
    try store.setFavorite(id: second.id, isFavorite: true)
    try store.setPinned(id: first.id, isPinned: true)
    try store.setFavorite(id: third.id, isFavorite: true)

    #expect(try store.query(favoritesOnly: true).map(\.id) == [first.id, third.id, second.id])

    try store.reorderFavorites(ids: [first.id, second.id, third.id])
    #expect(try store.query(favoritesOnly: true).map(\.id) == [first.id, second.id, third.id])

    try store.setPinned(id: second.id, isPinned: true)
    #expect(try store.query(favoritesOnly: true).map(\.id) == [second.id, first.id, third.id])
}

@Test func storePromotesExistingItemWhenCopiedAgain() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let first = try #require(try store.addText("重复内容", sourceAppName: "A", sourceAppBundleID: "a", maxItems: 20))
    _ = try #require(try store.addText("中间内容", sourceAppName: "B", sourceAppBundleID: "b", maxItems: 20))
    _ = try #require(try store.addText("最新内容", sourceAppName: "C", sourceAppBundleID: "c", maxItems: 20))

    Thread.sleep(forTimeInterval: 0.01)
    let promoted = try #require(try store.addText("重复内容", sourceAppName: "D", sourceAppBundleID: "d", maxItems: 20))
    let items = try store.query()

    #expect(promoted.id == first.id)
    #expect(items.map(\.id).first == first.id)
    #expect(try store.count() == 3)
    #expect(items.first?.sourceAppName == "D")
}

@Test func storeCanRestoreDeletedItem() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let item = try #require(try store.addText("可撤销删除", sourceAppName: "Tests", sourceAppBundleID: "tests", maxItems: 20))
    try store.setFavorite(id: item.id, isFavorite: true)
    let favoriteItem = try #require(try store.query(favoritesOnly: true).first)

    try store.deleteItem(id: favoriteItem.id)
    #expect(try store.count() == 0)

    try store.restoreItem(favoriteItem)
    let restored = try #require(try store.query().first)
    #expect(restored.id == favoriteItem.id)
    #expect(restored.fullText == "可撤销删除")
    #expect(restored.isFavorite)
}

@Test func storeCanRecordFileMetadataAndPromoteDuplicates() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let fileURL = directory.appendingPathComponent("测试文件.txt")
    _ = FileManager.default.createFile(atPath: fileURL.path, contents: Data("demo".utf8))

    let item = try #require(try store.addFileURLs([fileURL], sourceAppName: "Finder", sourceAppBundleID: "finder", maxItems: 20))
    _ = try #require(try store.addText("中间内容", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20))
    let promoted = try #require(try store.addFileURLs([fileURL], sourceAppName: "Finder", sourceAppBundleID: "finder", maxItems: 20))
    let metadata = try #require(ClipboardMetadataCodec.decode(ClipboardFileMetadata.self, from: promoted.metadataJSON))

    #expect(item.id == promoted.id)
    #expect(promoted.contentType == .file)
    #expect(metadata.paths == [fileURL.standardizedFileURL.path])
    #expect(try store.query().first?.id == item.id)
}

@Test func storeCanRecordAndRestoreImageMetadata() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))

    let imagePath = directory.appendingPathComponent("image.png").path
    let thumbnailPath = directory.appendingPathComponent("thumb.png").path
    let metadata = ClipboardImageMetadata(imagePath: imagePath, width: 320, height: 180, byteCount: 1234)
    let item = try #require(try store.addImage(
        metadata: metadata,
        thumbnailPath: thumbnailPath,
        contentHash: ClipboardNormalizer.hash(forResourceIdentifier: "image-test"),
        sourceAppName: "Preview",
        sourceAppBundleID: "preview",
        maxItems: 20
    ))

    try store.deleteItem(id: item.id)
    try store.restoreItem(item)
    let restored = try #require(try store.query().first)
    let restoredMetadata = try #require(ClipboardMetadataCodec.decode(ClipboardImageMetadata.self, from: restored.metadataJSON))

    #expect(restored.contentType == .image)
    #expect(restored.thumbnailPath == thumbnailPath)
    #expect(restoredMetadata == metadata)
}

@Test func storeMigratesOldSchemaForRichMetadataColumns() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let databaseURL = directory.appendingPathComponent("history.sqlite")

    var db: OpaquePointer?
    #expect(sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
    let createOldSchema = """
    CREATE TABLE clipboard_items (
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
    """
    #expect(sqlite3_exec(db, createOldSchema, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)

    let store = try HistoryStore(path: databaseURL)
    let metadata = ClipboardImageMetadata(imagePath: "/tmp/image.png", width: 10, height: 10, byteCount: 99)
    let item = try #require(try store.addImage(
        metadata: metadata,
        thumbnailPath: "/tmp/thumb.png",
        contentHash: ClipboardNormalizer.hash(forResourceIdentifier: "old-schema-image"),
        sourceAppName: nil,
        sourceAppBundleID: nil,
        maxItems: 20
    ))

    let restored = try #require(try store.query().first)
    #expect(restored.id == item.id)
    #expect(restored.thumbnailPath == "/tmp/thumb.png")
    #expect(ClipboardMetadataCodec.decode(ClipboardImageMetadata.self, from: restored.metadataJSON) == metadata)
}

@Test func storeClearsManagedImageResources() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))
    let resources = try makeManagedImageResourcePair()
    defer {
        try? FileManager.default.removeItem(atPath: resources.imagePath)
        try? FileManager.default.removeItem(atPath: resources.thumbnailPath)
    }

    _ = try #require(try store.addImage(
        metadata: ClipboardImageMetadata(imagePath: resources.imagePath, width: 10, height: 10, byteCount: 8),
        thumbnailPath: resources.thumbnailPath,
        contentHash: ClipboardNormalizer.hash(forResourceIdentifier: UUID().uuidString),
        sourceAppName: nil,
        sourceAppBundleID: nil,
        maxItems: 20
    ))

    try store.clearAll()

    #expect(!FileManager.default.fileExists(atPath: resources.imagePath))
    #expect(!FileManager.default.fileExists(atPath: resources.thumbnailPath))
}

@Test func storeTrimsManagedImageResources() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = try HistoryStore(path: directory.appendingPathComponent("history.sqlite"))
    let resources = try makeManagedImageResourcePair()
    defer {
        try? FileManager.default.removeItem(atPath: resources.imagePath)
        try? FileManager.default.removeItem(atPath: resources.thumbnailPath)
    }

    _ = try #require(try store.addImage(
        metadata: ClipboardImageMetadata(imagePath: resources.imagePath, width: 10, height: 10, byteCount: 8),
        thumbnailPath: resources.thumbnailPath,
        contentHash: ClipboardNormalizer.hash(forResourceIdentifier: UUID().uuidString),
        sourceAppName: nil,
        sourceAppBundleID: nil,
        maxItems: 20
    ))
    for index in 0..<20 {
        _ = try store.addText("trim-resource-\(index)", sourceAppName: nil, sourceAppBundleID: nil, maxItems: 20)
    }

    #expect(!FileManager.default.fileExists(atPath: resources.imagePath))
    #expect(!FileManager.default.fileExists(atPath: resources.thumbnailPath))
}

private func makeManagedImageResourcePair() throws -> (imagePath: String, thumbnailPath: String) {
    let baseDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CVAssistant", isDirectory: true)
        .appendingPathComponent("Resources", isDirectory: true)
    let imageDirectory = baseDirectory.appendingPathComponent("Images", isDirectory: true)
    let thumbnailDirectory = baseDirectory.appendingPathComponent("Thumbnails", isDirectory: true)
    try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: thumbnailDirectory, withIntermediateDirectories: true)

    let id = UUID().uuidString
    let imageURL = imageDirectory.appendingPathComponent("test-\(id).png")
    let thumbnailURL = thumbnailDirectory.appendingPathComponent("test-\(id).png")
    try Data("image".utf8).write(to: imageURL)
    try Data("thumb".utf8).write(to: thumbnailURL)
    return (imageURL.path, thumbnailURL.path)
}
