import AppKit
import Carbon
import CVAssistantCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let singleInstanceCoordinator = SingleInstanceCoordinator()
    private var store: HistoryStore!
    private var monitor: PasteboardMonitor!
    private var historyWindowController: HistoryWindowController!
    private var settingsWindowController: SettingsWindowController!
    private var hotKey: GlobalHotKey?
    private var statusItem: NSStatusItem!
    private var windowShortcutMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard singleInstanceCoordinator.acquire() else {
            singleInstanceCoordinator.requestActivationOfRunningInstance()
            NSApp.terminate(nil)
            return
        }

        do {
            store = try HistoryStore()
        } catch {
            showFatalError(error.localizedDescription)
            return
        }

        settingsWindowController = SettingsWindowController(settings: settings, store: store) { [weak self] in
            self?.quit()
        }
        historyWindowController = HistoryWindowController(store: store, settings: settings) { [weak self] in
            self?.showSettings()
        }
        monitor = PasteboardMonitor(store: store, settings: settings)
        monitor.start()
        configureStatusItem()
        configureHotKey()
        installWindowShortcutMonitor()
        installSingleInstanceActivationObserver()
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        if let windowShortcutMonitor {
            NSEvent.removeMonitor(windowShortcutMonitor)
        }
        singleInstanceCoordinator.release()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showHistory()
        return true
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.imagePosition = .imageLeading
        updateStatusIcon()
        rebuildMenu()
    }

    private func updateStatusIcon() {
        statusItem.button?.image = StatusItemIconFactory.makeIcon(isPaused: settings.isRecordingPaused)
        statusItem.button?.toolTip = settings.isRecordingPaused ? "CVAssistant：记录已暂停" : "CVAssistant：正在记录剪贴板"
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "显示剪贴板历史", action: #selector(showHistory), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: settings.isRecordingPaused ? "恢复记录" : "暂停记录", action: #selector(toggleRecording), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "设置...", action: #selector(showSettings), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "清空历史...", action: #selector(clearHistory), keyEquivalent: ""))
        menu.addItem(.separator())
        let syncItem = NSMenuItem(title: settings.iCloudSyncEnabled ? "iCloud 同步：已开启" : "iCloud 同步：未开启", action: nil, keyEquivalent: "")
        syncItem.isEnabled = false
        menu.addItem(syncItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
    }

    private func configureHotKey() {
        hotKey = GlobalHotKey(keyCode: UInt32(settings.hotKeyCode), modifiers: UInt32(settings.hotKeyModifiers)) { [weak self] in
            self?.showHistory()
        }
        hotKey?.register()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadHotKey),
            name: .cvAssistantHotKeyChanged,
            object: nil
        )
    }

    private func installSingleInstanceActivationObserver() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleActivationRequest(_:)),
            name: SingleInstanceCoordinator.activationNotificationName,
            object: nil
        )
    }

    private func installWindowShortcutMonitor() {
        windowShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard modifiers == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "w",
                  let window = NSApp.keyWindow
            else {
                return event
            }

            window.performClose(nil)
            return nil
        }
    }

    @objc private func reloadHotKey() {
        hotKey?.unregister()
        hotKey = GlobalHotKey(keyCode: UInt32(settings.hotKeyCode), modifiers: UInt32(settings.hotKeyModifiers)) { [weak self] in
            self?.showHistory()
        }
        hotKey?.register()
    }

    @objc private func handleActivationRequest(_ notification: Notification) {
        showHistory()
    }

    @objc private func showHistory() {
        historyWindowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        historyWindowController.refreshAndFocus()
    }

    @objc private func showSettings() {
        settingsWindowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleRecording() {
        settings.isRecordingPaused.toggle()
        updateStatusIcon()
        rebuildMenu()
    }

    @objc private func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "清空剪贴板历史？"
        alert.informativeText = "此操作会删除本机保存的所有剪贴板历史。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else {
            return
        }

        do {
            try store.clearAll()
            historyWindowController.refreshAndFocus()
        } catch {
            showError(error.localizedDescription)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showFatalError(_ message: String) {
        showError(message)
        NSApp.terminate(nil)
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "CVAssistant 出错了"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.runModal()
    }
}
