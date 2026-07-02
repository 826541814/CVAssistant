import Foundation
import Testing
@testable import CVAssistantCore

@Test func normalizerDetectsURLAndHashesNormalizedText() {
    let text = " https://example.com/path \n"
    #expect(ClipboardNormalizer.contentType(for: text) == .url)
    #expect(ClipboardNormalizer.hash(for: text) == ClipboardNormalizer.hash(for: "https://example.com/path"))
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
