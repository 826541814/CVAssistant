import AppKit
import CVAssistantCore

final class PasteboardMonitor: @unchecked Sendable {
    private let pasteboard: NSPasteboard
    private let store: HistoryStore
    private let settings: AppSettings
    private var timer: Timer?
    private var lastChangeCount: Int
    private var suppressedHash: String?

    init(
        pasteboard: NSPasteboard = .general,
        store: HistoryStore,
        settings: AppSettings
    ) {
        self.pasteboard = pasteboard
        self.store = store
        self.settings = settings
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
                    sourceAppName: app?.localizedName,
                    sourceAppBundleID: app?.bundleIdentifier,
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
}
