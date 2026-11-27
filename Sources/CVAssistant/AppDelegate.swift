import AppKit
import Carbon
import CVAssistantCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let translationSettings = TranslationSettings()
    private let singleInstanceCoordinator = SingleInstanceCoordinator()
    private var store: HistoryStore!
    private var monitor: PasteboardMonitor!
    private var historyWindowController: HistoryWindowController!
    private var settingsWindowController: SettingsWindowController!
    private var translatorWindowController: TranslatorWindowController!
    private var hotKeys: [GlobalHotKey] = []
    private var statusItem: NSStatusItem!
    private var windowShortcutMonitor: Any?
    private let updateChecker = UpdateChecker()
    private var isCheckingForUpdates = false
    private var bundleReplacementWatcher: BundleReplacementWatcher?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if singleInstanceCoordinator.acquire() {
            startApp()
            return
        }
        // 已有实例在运行。如果它来自覆盖安装前的旧文件，让它退出并由当前进程接管；否则只唤起它。
        guard singleInstanceCoordinator.shouldTakeOverRunningInstance() else {
            singleInstanceCoordinator.requestActivationOfRunningInstance()
            NSApp.terminate(nil)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if await singleInstanceCoordinator.takeOverRunningInstance() {
                startApp()
            } else {
                singleInstanceCoordinator.requestActivationOfRunningInstance()
                NSApp.terminate(nil)
            }
        }
    }

    private func startApp() {
        do {
            store = try HistoryStore()
        } catch {
            showFatalError(error.localizedDescription)
            return
        }

        settingsWindowController = SettingsWindowController(
            settings: settings,
            translationSettings: translationSettings,
            store: store,
            onCheckUpdates: { [weak self] in self?.checkForUpdates() },
            onQuit: { [weak self] in self?.quit() }
        )
        historyWindowController = HistoryWindowController(store: store, settings: settings) { [weak self] in
            self?.showSettings()
        }
        monitor = PasteboardMonitor(store: store, settings: settings)
        monitor.start()
        translatorWindowController = TranslatorWindowController(
            translationSettings: translationSettings,
            historyStore: TranslationHistoryStore(),
            readSelection: { [weak self] in await self?.readSelectedText() },
            writeToPasteboardWithoutRecording: { [weak self] text in self?.writeToPasteboardWithoutRecording(text) },
            onOpenSettings: { [weak self] in self?.showSettings(page: .translation) }
        )
        historyWindowController.onTranslate = { [weak self] text in
            self?.translatorWindowController.translate(text: text)
        }
        configureStatusItem()
        MainMenuBuilder.install()
        configureHotKey()
        installWindowShortcutMonitor()
        installSingleInstanceActivationObserver()
        bundleReplacementWatcher = BundleReplacementWatcher()
        bundleReplacementWatcher?.start()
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
        menu.addItem(NSMenuItem(title: "翻译选中文字", action: #selector(translateSelection), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "显示翻译窗口", action: #selector(showTranslator), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: settings.isRecordingPaused ? "恢复记录" : "暂停记录", action: #selector(toggleRecording), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "设置...", action: #selector(showSettingsFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "检查更新...", action: #selector(checkForUpdates), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "清空历史...", action: #selector(clearHistory), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
    }

    private func configureHotKey() {
        registerHotKeys()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadHotKey),
            name: .cvAssistantHotKeyChanged,
            object: nil
        )
    }

    private func registerHotKeys() {
        hotKeys.forEach { $0.unregister() }
        let bindings: [(HotKeyCombo, () -> Void)] = [
            (settings.historyHotKey, { [weak self] in self?.showHistory() }),
            (settings.translateSelectionHotKey, { [weak self] in self?.translateSelection() }),
            (settings.showTranslatorHotKey, { [weak self] in self?.showTranslator() })
        ]
        hotKeys = bindings.map { combo, action in
            let hotKey = GlobalHotKey(keyCode: UInt32(combo.keyCode), modifiers: UInt32(combo.modifiers), action: action)
            hotKey.register()
            return hotKey
        }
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
        registerHotKeys()
    }

    @objc private func handleActivationRequest(_ notification: Notification) {
        showHistory()
    }

    @objc private func showHistory() {
        // 历史面板是 non-activating panel：不激活 CVAssistant，前台 App 保持不变，
        // 这样双击条目时 Command+V 能落到用户原来的输入焦点上。
        historyWindowController.refreshAndFocus()
    }

    @objc private func showSettingsFromMenu() {
        showSettings()
    }

    private func showSettings() {
        settingsWindowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showSettings(page: SettingsWindowController.Page) {
        settingsWindowController.select(page: page)
        showSettings()
    }

    @objc private func translateSelection() {
        // 读取选中文字需要辅助功能权限；未授权时弹出系统提示，窗口仍会打开供手动输入。
        _ = PasteSimulator.isTrusted(prompt: true)
        translatorWindowController.translateSelection()
    }

    @objc private func showTranslator() {
        translatorWindowController.showLastResult()
    }

    /// 翻译窗口复制/插入的内容不进入剪贴板历史。
    private func writeToPasteboardWithoutRecording(_ text: String) {
        monitor.suspend()
        defer { monitor.resume() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func readSelectedText() async -> String? {
        guard PasteSimulator.isTrusted(prompt: false) else { return nil }
        return await SelectionReader.readSelectedText(
            suspendRecording: { [weak self] in self?.monitor.suspend() },
            resumeRecording: { [weak self] in self?.monitor.resume() }
        )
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

    @objc private func checkForUpdates() {
        guard !isCheckingForUpdates else {
            showInfo(title: "正在检查更新", message: "请稍候，CVAssistant 正在获取最新版本。")
            return
        }

        isCheckingForUpdates = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isCheckingForUpdates = false }

            do {
                let result = try await self.updateChecker.check()
                self.showUpdateResult(result)
            } catch {
                self.showError(title: "检查更新失败", message: error.localizedDescription)
            }
        }
    }

    private func showUpdateResult(_ result: UpdateCheckResult) {
        switch result {
        case .upToDate:
            showInfo(
                title: "当前已是最新版本",
                message: "你正在使用 \(AppVersion.displayText)。"
            )
        case .updateAvailable(let update):
            let alert = NSAlert()
            alert.messageText = "发现新版本 \(update.latestVersion)"
            let releaseNotes = trimmedReleaseNotes(update.releaseNotes)
            alert.informativeText = releaseNotes.isEmpty
                ? "当前版本：\(update.currentVersion)。点击“下载更新”会打开最新版本下载页面。"
                : "当前版本：\(update.currentVersion)。\n\n\(releaseNotes)"
            alert.addButton(withTitle: "下载更新")
            alert.addButton(withTitle: "稍后")
            alert.alertStyle = .informational

            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(update.downloadURL)
            }
        }
    }

    private func trimmedReleaseNotes(_ notes: String) -> String {
        let normalized = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count > 700 else {
            return normalized
        }
        return String(normalized.prefix(700)) + "..."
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

    private func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showInfo(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.runModal()
    }
}
