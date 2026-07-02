import Foundation
import ImageIO
import UniformTypeIdentifiers

struct StoredClipboardImage {
    let imagePath: String
    let thumbnailPath: String?
}

struct PreparedClipboardImage {
    let pngData: Data
    let thumbnailData: Data?
    let width: Int
    let height: Int
}

final class ClipboardResourceStore: @unchecked Sendable {
    static let shared = ClipboardResourceStore()

    private let imageDirectory: URL
    private let thumbnailDirectory: URL
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let baseDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CVAssistant", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
        imageDirectory = baseDirectory.appendingPathComponent("Images", isDirectory: true)
        thumbnailDirectory = baseDirectory.appendingPathComponent("Thumbnails", isDirectory: true)
    }

    func saveImage(pngData: Data, thumbnailData: Data?, contentHash: String) throws -> StoredClipboardImage {
        try fileManager.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: thumbnailDirectory, withIntermediateDirectories: true)

        let imageURL = imageDirectory.appendingPathComponent("\(contentHash).png")
        if !fileManager.fileExists(atPath: imageURL.path) {
            try pngData.write(to: imageURL, options: .atomic)
        }

        var thumbnailPath: String?
        if let thumbnailData {
            let thumbnailURL = thumbnailDirectory.appendingPathComponent("\(contentHash).png")
            if !fileManager.fileExists(atPath: thumbnailURL.path) {
                try thumbnailData.write(to: thumbnailURL, options: .atomic)
            }
            thumbnailPath = thumbnailURL.path
        }

        return StoredClipboardImage(imagePath: imageURL.path, thumbnailPath: thumbnailPath)
    }
}

enum ClipboardImageProcessor {
    static func prepareImage(from data: Data, thumbnailMaxPixel: Int = 56) -> PreparedClipboardImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let pngData = pngRepresentation(from: image)
        else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixel
        ]
        let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)

        return PreparedClipboardImage(
            pngData: pngData,
            thumbnailData: thumbnail.flatMap { pngRepresentation(from: $0) },
            width: image.width,
            height: image.height
        )
    }

    private static func pngRepresentation(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }
}
