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
    private var suspendCount = 0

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

    /// 暂停记录（可嵌套）。恢复时跳过暂停期间发生的所有剪贴板变化。
    func suspend() {
        suspendCount += 1
    }

    func resume() {
        suspendCount = max(0, suspendCount - 1)
        if suspendCount == 0 {
            lastChangeCount = pasteboard.changeCount
        }
    }

    private func poll() {
        guard suspendCount == 0 else {
            return
        }
        guard !settings.isRecordingPaused else {
            lastChangeCount = pasteboard.changeCount
            return
        }
        guard pasteboard.changeCount != lastChangeCount else {
            return
        }
        lastChangeCount = pasteboard.changeCount

        // 带“不要记录”标记的内容（剪贴板同步、远程控制、密码管理器等）直接跳过。
        let types = (pasteboard.types ?? []).map(\.rawValue)
        guard !ClipboardFilter.containsIgnoredMarker(types) else {
            return
        }

        // 排除名单同时检查前台 App 和剪贴板声明的写入方：后台程序写入时前台往往是别的 App。
        let app = NSWorkspace.shared.frontmostApplication
        let declaredSource = ClipboardFilter.declaredSourceBundleID(
            pasteboard.string(forType: NSPasteboard.PasteboardType(ClipboardFilter.sourceType))
        )
        guard !settings.isExcluded(bundleID: app?.bundleIdentifier),
              !settings.isExcluded(bundleID: declaredSource)
        else {
            return
        }
        let declaredSourceApp = declaredSource.flatMap { bundleID in
            NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }
        }
        let sourceAppName = declaredSource == nil ? app?.localizedName : (declaredSourceApp?.localizedName ?? declaredSource)
        let sourceAppBundleID = declaredSource ?? app?.bundleIdentifier

        if let pasteboardURLs = fileURLsFromPasteboard(), !pasteboardURLs.isEmpty {
            // 全是临时目录下的隐藏文件（例如向日葵的 /tmp/.N-sunloginclient...）：不记录，也不退回记录路径文字。
            guard !ClipboardFilter.shouldIgnoreFiles(paths: pasteboardURLs.map { $0.standardizedFileURL.path }) else {
                return
            }
            // 混在正常文件里的临时隐藏文件也去掉。
            let fileURLs = pasteboardURLs.filter {
                !ClipboardFilter.isTemporaryHiddenFile(path: $0.standardizedFileURL.path)
            }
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
