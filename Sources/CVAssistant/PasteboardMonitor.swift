import AppKit
import CVAssistantCore

final class PasteboardMonitor: @unchecked Sendable {
    private let pasteboard: NSPasteboard
    private let store: HistoryStore
    private let settings: AppSettings
    private let resourceStore: ClipboardResourceStore
    private var timer: Timer?
    private var lastChangeCount: Int
    private var suppressedHash: String?

    init(
        pasteboard: NSPasteboard = .general,
        store: HistoryStore,
        settings: AppSettings,
        resourceStore: ClipboardResourceStore = .shared
    ) {
        self.pasteboard = pasteboard
        self.store = store
        self.settings = settings
        self.resourceStore = resourceStore
        self.lastChangeCount = pasteboard.changeCount
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(suppressClipboardHash(_:)),
            name: .cvAssistantSuppressClipboardHash,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard !settings.isRecordingPaused else {
            lastChangeCount = pasteboard.changeCount
            return
        }
        guard pasteboard.changeCount != lastChangeCount else {
            return
        }
        lastChangeCount = pasteboard.changeCount

        let app = NSWorkspace.shared.frontmostApplication
        guard !settings.isExcluded(bundleID: app?.bundleIdentifier) else {
            return
        }
        let sourceAppName = app?.localizedName
        let sourceAppBundleID = app?.bundleIdentifier

        if let fileURLs = fileURLsFromPasteboard(), !fileURLs.isEmpty {
            let paths = fileURLs.map { $0.standardizedFileURL.path }
            let hash = ClipboardNormalizer.hash(forFilePaths: paths)
            if hash == suppressedHash {
                suppressedHash = nil
                return
            }

            DispatchQueue.global(qos: .utility).async { [store, settings] in
                do {
                    _ = try store.addFileURLs(
                        fileURLs,
                        sourceAppName: sourceAppName,
                        sourceAppBundleID: sourceAppBundleID,
                        maxItems: settings.maxHistoryItems
                    )
                } catch {
                    NSLog("CVAssistant failed to store clipboard item")
                }
            }
            return
        }

        if let imageData = imageDataFromPasteboard() {
            let suppressedHashSnapshot = suppressedHash
            DispatchQueue.global(qos: .utility).async { [store, settings, resourceStore, weak self] in
                guard let preparedImage = ClipboardImageProcessor.prepareImage(from: imageData) else {
                    return
                }

                let hash = ClipboardNormalizer.hash(for: preparedImage.pngData)
                if hash == suppressedHashSnapshot {
                    DispatchQueue.main.async {
                        self?.suppressedHash = nil
                    }
                    return
                }

                do {
                    let storedImage = try resourceStore.saveImage(
                        pngData: preparedImage.pngData,
                        thumbnailData: preparedImage.thumbnailData,
                        contentHash: hash
                    )
                    let metadata = ClipboardImageMetadata(
                        imagePath: storedImage.imagePath,
                        width: preparedImage.width,
                        height: preparedImage.height,
                        byteCount: preparedImage.pngData.count
                    )
                    _ = try store.addImage(
                        metadata: metadata,
                        thumbnailPath: storedImage.thumbnailPath,
                        contentHash: hash,
                        sourceAppName: sourceAppName,
                        sourceAppBundleID: sourceAppBundleID,
                        maxItems: settings.maxHistoryItems
                    )
                } catch {
                    NSLog("CVAssistant failed to store clipboard item")
                }
            }
            return
        }

        guard let text = pasteboard.string(forType: .string) else {
            return
        }
        let hash = ClipboardNormalizer.hash(for: text)
        if hash == suppressedHash {
            suppressedHash = nil
            return
        }

        DispatchQueue.global(qos: .utility).async { [store, settings] in
            do {
                _ = try store.addText(
                    text,
                    sourceAppName: sourceAppName,
                    sourceAppBundleID: sourceAppBundleID,
                    maxItems: settings.maxHistoryItems
                )
            } catch {
                // Clipboard payloads must not be logged. Keep failure intentionally generic.
                NSLog("CVAssistant failed to store clipboard item")
            }
        }
    }

    @objc private func suppressClipboardHash(_ notification: Notification) {
        suppressedHash = notification.object as? String
    }

    private func fileURLsFromPasteboard() -> [URL]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        guard let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: options) else {
            return nil
        }
        return objects.compactMap { object in
            let url: URL?
            if let swiftURL = object as? URL {
                url = swiftURL
            } else if let nsURL = object as? NSURL {
                url = nsURL as URL
            } else {
                url = nil
            }
            guard let url, url.isFileURL else { return nil }
            return url
        }
    }

    private func imageDataFromPasteboard() -> Data? {
        let imageTypes: [NSPasteboard.PasteboardType] = [
            .png,
            .tiff,
            NSPasteboard.PasteboardType("public.jpeg"),
            NSPasteboard.PasteboardType("public.heic"),
            NSPasteboard.PasteboardType("public.heif"),
            NSPasteboard.PasteboardType("com.adobe.pdf")
        ]
        for type in imageTypes {
            if let data = pasteboard.data(forType: type) {
                return data
            }
        }

        if let image = NSImage(pasteboard: pasteboard), let tiffData = image.tiffRepresentation {
            return tiffData
        }
        return nil
    }
}
