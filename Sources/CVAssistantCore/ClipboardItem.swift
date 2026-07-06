import CryptoKit
import Foundation

public enum ClipboardContentType: String, Codable, Sendable {
    case plainText
    case url
    case image
    case file
}

public struct ClipboardItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let contentType: ClipboardContentType
    public let previewText: String
    public let fullText: String
    public let metadataJSON: String?
    public let thumbnailPath: String?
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
        metadataJSON: String? = nil,
        thumbnailPath: String? = nil,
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
        self.metadataJSON = metadataJSON
        self.thumbnailPath = thumbnailPath
        self.sourceAppName = sourceAppName
        self.sourceAppBundleID = sourceAppBundleID
        self.contentHash = contentHash
        self.createdAt = createdAt
        self.useCount = useCount
        self.isFavorite = isFavorite
        self.isPinned = isPinned
    }
}

public struct ClipboardFileMetadata: Codable, Equatable, Sendable {
    public let paths: [String]

    public init(paths: [String]) {
        self.paths = paths
    }
}

public struct ClipboardImageMetadata: Codable, Equatable, Sendable {
    public let imagePath: String
    public let width: Int
    public let height: Int
    public let byteCount: Int

    public init(imagePath: String, width: Int, height: Int, byteCount: Int) {
        self.imagePath = imagePath
        self.width = width
        self.height = height
        self.byteCount = byteCount
    }
}

public enum ClipboardMetadataCodec {
    public static func encode<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from json: String?) -> T? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        return try? decoder.decode(type, from: data)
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
        return hash(for: data)
    }

    public static func hash(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func hash(forResourceIdentifier identifier: String) -> String {
        let data = Data(identifier.utf8)
        return hash(for: data)
    }

    public static func hash(forFilePaths paths: [String]) -> String {
        hash(forResourceIdentifier: "file:\(paths.joined(separator: "\u{1F}"))")
    }
}

public enum ClipboardLinkExtractor {
    public static func links(in text: String, limit: Int = 10) -> [URL] {
        let normalized = ClipboardNormalizer.normalizedText(text)
        guard !normalized.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else {
            return []
        }

        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        var links: [URL] = []
        var seen = Set<String>()

        detector.enumerateMatches(in: normalized, options: [], range: range) { result, _, stop in
            guard let url = result?.url,
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  url.host != nil
            else {
                return
            }

            let key = url.absoluteString
            guard !seen.contains(key) else { return }
            seen.insert(key)
            links.append(url)
            if links.count >= limit {
                stop.pointee = true
            }
        }

        return links
    }

    public static func summary(for text: String) -> String? {
        let links = links(in: text)
        guard let first = links.first else { return nil }
        let host = first.host ?? first.absoluteString
        if links.count == 1 {
            return "含链接：\(host)"
        }
        return "含 \(links.count) 个链接：\(host)"
    }
}
