import CryptoKit
import Foundation

public enum ClipboardContentType: String, Codable, Sendable {
    case plainText
    case url
}

public struct ClipboardItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let contentType: ClipboardContentType
    public let previewText: String
    public let fullText: String
    public let sourceAppName: String?
    public let sourceAppBundleID: String?
    public let contentHash: String
    public let createdAt: Date
    public let useCount: Int
    public let isFavorite: Bool
    public let isPinned: Bool

    public init(
        id: String = UUID().uuidString,
        contentType: ClipboardContentType,
        previewText: String,
        fullText: String,
        sourceAppName: String?,
        sourceAppBundleID: String?,
        contentHash: String,
        createdAt: Date = Date(),
        useCount: Int = 0,
        isFavorite: Bool = false,
        isPinned: Bool = false
    ) {
        self.id = id
        self.contentType = contentType
        self.previewText = previewText
        self.fullText = fullText
        self.sourceAppName = sourceAppName
        self.sourceAppBundleID = sourceAppBundleID
        self.contentHash = contentHash
        self.createdAt = createdAt
        self.useCount = useCount
        self.isFavorite = isFavorite
        self.isPinned = isPinned
    }
}

public enum ClipboardNormalizer {
    public static func normalizedText(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func preview(for text: String, limit: Int = 320) -> String {
        let normalized = normalizedText(text)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        let lines = normalized.components(separatedBy: .newlines)
        let threeLinePreview = lines.prefix(3).joined(separator: "\n")
        let hasMoreLines = lines.count > 3

        if threeLinePreview.count <= limit {
            return hasMoreLines ? threeLinePreview + "..." : threeLinePreview
        }
        let endIndex = threeLinePreview.index(threeLinePreview.startIndex, offsetBy: limit)
        return String(threeLinePreview[..<endIndex]) + "..."
    }

    public static func contentType(for text: String) -> ClipboardContentType {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil
        else {
            return .plainText
        }
        return .url
    }

    public static func hash(for text: String) -> String {
        let data = Data(normalizedText(text).utf8)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
