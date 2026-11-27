import Foundation

/// 一条翻译记录。
public struct TranslationRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let sourceText: String
    public let resultText: String
    public let sourceLanguage: TranslationLanguage?
    public let targetLanguage: TranslationLanguage
    public let providerName: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceText: String,
        resultText: String,
        sourceLanguage: TranslationLanguage?,
        targetLanguage: TranslationLanguage,
        providerName: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceText = sourceText
        self.resultText = resultText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.providerName = providerName
        self.createdAt = createdAt
    }
}

/// 翻译记录，独立于剪贴板历史，保存在 Application Support/CVAssistant/translation-history.json。
public final class TranslationHistoryStore: @unchecked Sendable {
    public static let defaultLimit = 200

    private let fileURL: URL
    private let limit: Int
    private let lock = NSLock()
    private var records: [TranslationRecord]

    public convenience init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(fileURL: base.appendingPathComponent("CVAssistant/translation-history.json"))
    }

    public init(fileURL: URL, limit: Int = TranslationHistoryStore.defaultLimit) {
        self.fileURL = fileURL
        self.limit = max(1, limit)
        records = Self.load(from: fileURL)
    }

    /// 最新的在前。
    public var all: [TranslationRecord] {
        lock.withLock { records }
    }

    public var latest: TranslationRecord? {
        lock.withLock { records.first }
    }

    /// 新增记录；同一原文 + 目标语言只保留最新一条。
    public func add(_ record: TranslationRecord) throws {
        try mutate { records in
            records.removeAll { $0.sourceText == record.sourceText && $0.targetLanguage == record.targetLanguage }
            records.insert(record, at: 0)
            if records.count > limit {
                records.removeLast(records.count - limit)
            }
        }
    }

    public func remove(id: UUID) throws {
        try mutate { records in records.removeAll { $0.id == id } }
    }

    public func clear() throws {
        try mutate { records in records.removeAll() }
    }

    private func mutate(_ change: (inout [TranslationRecord]) -> Void) throws {
        try lock.withLock {
            var updated = records
            change(&updated)
            try Self.write(updated, to: fileURL)
            records = updated
        }
    }

    private static func load(from url: URL) -> [TranslationRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([TranslationRecord].self, from: data)) ?? []
    }

    private static func write(_ records: [TranslationRecord], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try data.write(to: url, options: [.atomic])
    }
}
