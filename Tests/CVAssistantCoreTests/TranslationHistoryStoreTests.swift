import Foundation
import Testing
@testable import CVAssistantCore

private func makeStoreURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("CVAssistantTranslationHistory-\(UUID().uuidString)")
        .appendingPathComponent("translation-history.json")
}

private func record(_ source: String, target: TranslationLanguage = .simplifiedChinese, result: String = "译文") -> TranslationRecord {
    TranslationRecord(sourceText: source, resultText: result, sourceLanguage: .english, targetLanguage: target, providerName: "DeepSeek")
}

@Test func translationHistoryPersistsNewestFirst() throws {
    let url = makeStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let store = TranslationHistoryStore(fileURL: url)
    #expect(store.all.isEmpty)
    try store.add(record("one"))
    try store.add(record("two"))

    let reloaded = TranslationHistoryStore(fileURL: url)
    #expect(reloaded.all.map(\.sourceText) == ["two", "one"])
    #expect(reloaded.latest?.sourceText == "two")
}

@Test func translationHistoryDeduplicatesAndTrims() throws {
    let url = makeStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let store = TranslationHistoryStore(fileURL: url, limit: 3)
    try store.add(record("a"))
    try store.add(record("b"))
    try store.add(record("a", result: "新译文"))
    #expect(store.all.map(\.sourceText) == ["a", "b"])
    #expect(store.latest?.resultText == "新译文")

    try store.add(record("a", target: .japanese))
    try store.add(record("c"))
    #expect(store.all.count == 3)
    #expect(store.all.map(\.sourceText) == ["c", "a", "a"])
}

@Test func translationHistoryRemovesAndClears() throws {
    let url = makeStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let store = TranslationHistoryStore(fileURL: url)
    let first = record("x")
    try store.add(first)
    try store.add(record("y"))
    try store.remove(id: first.id)
    #expect(store.all.map(\.sourceText) == ["y"])
    try store.clear()
    #expect(TranslationHistoryStore(fileURL: url).all.isEmpty)
}

@Test func translationHistoryIgnoresCorruptFile() throws {
    let url = makeStoreURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: url)
    #expect(TranslationHistoryStore(fileURL: url).all.isEmpty)
}
