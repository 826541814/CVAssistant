import AppKit
import Carbon
import CVAssistantCore
import ServiceManagement
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let frameStoreName = "settings"
    private let settings: AppSettings
    private let translationSettings: TranslationSettings
    private let store: HistoryStore
    private let onCheckUpdates: () -> Void
    private let onQuit: () -> Void

    private let loginItemSwitch = NSSwitch()
    private var loginItemRow: SettingsRowView?
    private let maxItemsField = NSTextField()
    private var historyCountRow: SettingsRowView?
    private let historyShortcutRecorder = ShortcutRecorderButton()
    private let translateShortcutRecorder = ShortcutRecorderButton()
    private let translatorShortcutRecorder = ShortcutRecorderButton()
    private let shortcutStatusLabel = SettingsForm.secondary("", size: 12)
    private let excludedSection = SettingsSectionView()

    private let splitViewController = NSSplitViewController()
    private let sidebarTableView = NSTableView()
    private var detailContainer = NSView()
    private var currentPage: Page = .history

    enum Page {
        case history, preferences, privacy, translation, shortcuts, general

        var title: String {
            switch self {
            case .history: return "历史记录"
            case .preferences: return "偏好设置"
            case .privacy: return "隐私"
            case .translation: return "翻译服务"
            case .shortcuts: return "快捷键"
            case .general: return "通用设置"
            }
        }

        var icon: String {
            switch self {
            case .history: return "clock"
            case .preferences: return "slider.horizontal.3"
            case .privacy: return "hand.raised"
            case .translation: return "character.bubble"
            case .shortcuts: return "keyboard"
            case .general: return "gearshape"
            }
        }
    }

    private enum SidebarItem {
        case header(String)
        case page(Page)
    }

    private let sidebarItems: [SidebarItem] = [
        .header("剪贴板"), .page(.history), .page(.preferences), .page(.privacy),
        .header("翻译"), .page(.translation),
        .header("通用"), .page(.shortcuts), .page(.general),
    ]

    private enum ShortcutKind {
        case history, translateSelection, showTranslator
    }

    init(
        settings: AppSettings,
        translationSettings: TranslationSettings,
        store: HistoryStore,
        onCheckUpdates: @escaping () -> Void = {},
        onQuit: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.settings = settings
        self.translationSettings = translationSettings
        self.store = store
        self.onCheckUpdates = onCheckUpdates
        self.onQuit = onQuit
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "CVAssistant 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 700, height: 460)
        WindowFrameStore.restore(window, named: Self.frameStoreName)
        super.init(window: window)
        window.delegate = self
        buildUI()
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    func select(page: Page) {
        guard let row = sidebarItems.firstIndex(where: {
            if case .page(let candidate) = $0 { return candidate == page }
            return false
        }) else { return }
        sidebarTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        showDetail(page)
    }

    override func showWindow(_ sender: Any?) {
        refresh()
        super.showWindow(sender)
    }

    func windowDidMove(_ notification: Notification) { saveWindowFrame() }
    func windowDidResize(_ notification: Notification) { saveWindowFrame() }
    func windowWillClose(_ notification: Notification) { saveWindowFrame() }

    private func saveWindowFrame() {
        guard let window else { return }
        WindowFrameStore.save(window, named: Self.frameStoreName)
    }

    // MARK: - Build UI

    private func buildUI() {
        guard let window else { return }

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: makeSidebarViewController())
        sidebarItem.minimumThickness = 190
        sidebarItem.maximumThickness = 240
        sidebarItem.canCollapse = false

        let detailVC = NSViewController()
        detailContainer = NSView()
        detailContainer.translatesAutoresizingMaskIntoConstraints = false
        detailVC.view = detailContainer
        let detailItem = NSSplitViewItem(viewController: detailVC)
        detailItem.minimumThickness = 480

        splitViewController.addSplitViewItem(sidebarItem)
        splitViewController.addSplitViewItem(detailItem)
        window.contentViewController = splitViewController

        select(page: .history)
    }

    private func makeSidebarViewController() -> NSViewController {
        let vc = NSViewController()
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SidebarColumn"))
        sidebarTableView.addTableColumn(column)
        sidebarTableView.headerView = nil
        sidebarTableView.style = .sourceList
        sidebarTableView.backgroundColor = .clear
        sidebarTableView.dataSource = self
        sidebarTableView.delegate = self

        scrollView.documentView = sidebarTableView
        vc.view = scrollView
        return vc
    }

    // MARK: - Sidebar

    func numberOfRows(in tableView: NSTableView) -> Int {
        sidebarItems.count
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .header = sidebarItems[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .page = sidebarItems[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = sidebarItems[row] { return 28 }
        return 30
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch sidebarItems[row] {
        case .header(let title):
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .tertiaryLabelColor
            let cell = NSTableCellView()
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                label.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -4),
            ])
            return cell
        case .page(let page):
            return makeSidebarCell(page: page)
        }
    }

    private func makeSidebarCell(page: Page) -> NSView {
        let cell = NSTableCellView()
        let imageView = NSImageView(image: NSImage(systemSymbolName: page.icon, accessibilityDescription: page.title) ?? NSImage())
        imageView.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        let textField = NSTextField(labelWithString: page.title)
        textField.font = .systemFont(ofSize: 13)
        textField.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(imageView)
        cell.addSubview(textField)
        cell.imageView = imageView
        cell.textField = textField
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 20),
            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 8),
            textField.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebarTableView.selectedRow
        guard row >= 0, case .page(let page) = sidebarItems[row], page != currentPage || detailContainer.subviews.isEmpty else { return }
        showDetail(page)
    }

    // MARK: - Pages

    private func showDetail(_ page: Page) {
        currentPage = page
        window?.title = "\(page.title) — CVAssistant 设置"
        detailContainer.subviews.forEach { $0.removeFromSuperview() }

        let pane: NSView
        switch page {
        case .history: pane = makeHistoryPane()
        case .preferences: pane = makePreferencesPane()
        case .privacy: pane = makePrivacyPane()
        case .translation: pane = TranslationSettingsPane(settings: translationSettings)
        case .shortcuts: pane = makeShortcutPane()
        case .general: pane = makeGeneralPane()
        }
        pane.translatesAutoresizingMaskIntoConstraints = false
        detailContainer.addSubview(pane)
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo: detailContainer.topAnchor),
            pane.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            pane.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor),
            pane.bottomAnchor.constraint(equalTo: detailContainer.bottomAnchor),
        ])
        refresh()
    }

    private func makePreferencesPane() -> NSView {
        let page = SettingsPageView(title: "偏好设置")
        let section = SettingsSectionView()
        let rows: [(String, String, Bool, Selector)] = [
            ("清空搜索", "下次打开时搜索框为空，列表从最新记录开始。",
             settings.clearsSearchOnHide, #selector(toggleClearsSearch(_:))),
            ("回到“全部”标签", "关闭后会保留上次停留的“全部”或“收藏”（可用 Tab 切换）。",
             settings.resetsFilterModeOnHide, #selector(toggleResetsFilterMode(_:))),
            ("收藏分组回到“全部”", "关闭后会保留上次选中的收藏分组。",
             settings.resetsFavoriteGroupOnHide, #selector(toggleResetsFavoriteGroup(_:))),
        ]
        for (title, detail, isOn, action) in rows {
            let toggle = NSSwitch()
            toggle.state = isOn ? .on : .off
            toggle.target = self
            toggle.action = action
            section.addRow(title: title, detail: detail, accessory: toggle)
        }
        page.addSection(
            section, header: "历史窗口隐藏后",
            footer: "粘贴、按 Esc、点到其它 App 等方式关闭历史窗口时生效。"
        )
        return page
    }

    @objc private func toggleClearsSearch(_ sender: NSSwitch) {
        settings.clearsSearchOnHide = sender.state == .on
    }

    @objc private func toggleResetsFilterMode(_ sender: NSSwitch) {
        settings.resetsFilterModeOnHide = sender.state == .on
    }

    @objc private func toggleResetsFavoriteGroup(_ sender: NSSwitch) {
        settings.resetsFavoriteGroupOnHide = sender.state == .on
    }

    private func makeHistoryPane() -> NSView {
        let page = SettingsPageView(title: "历史记录")

        maxItemsField.alignment = .right
        maxItemsField.placeholderString = "500"
        maxItemsField.bezelStyle = .roundedBezel
        maxItemsField.target = self
        maxItemsField.action = #selector(saveMaxItems)
        maxItemsField.translatesAutoresizingMaskIntoConstraints = false
        maxItemsField.widthAnchor.constraint(equalToConstant: 80).isActive = true

        let section = SettingsSectionView()
        historyCountRow = section.addRow(title: "最大历史条数", detail: "", accessory: maxItemsField)
        page.addSection(section, header: "保留策略", footer: "建议保留 500 条左右（20 ~ 5000）。降低上限后，旧的非收藏记录会被清理，收藏不受影响。输入后按 Return 保存。")
        return page
    }

    private func makePrivacyPane() -> NSView {
        let page = SettingsPageView(title: "隐私")
        page.addSection(
            excludedSection, header: "排除 App",
            footer: "被排除 App 中复制的内容不会进入剪贴板历史。适合密码管理器、银行、企业内网工具等敏感应用。"
        )

        let notes = SettingsSectionView()
        notes.addRow(title: "本地存储", detail: "剪贴板历史和翻译记录只保存在本机；日志不会记录剪贴板正文。", accessory: nil)
        notes.addRow(title: "翻译内容", detail: "只有你主动翻译的文字会发送给设置中的翻译服务商。", accessory: nil)
        page.addSection(notes, header: "隐私说明")
        return page
    }

    private func makeShortcutPane() -> NSView {
        let page = SettingsPageView(title: "快捷键")
        let section = SettingsSectionView()
        let rows: [(String, String, ShortcutRecorderButton, ShortcutKind)] = [
            ("呼出剪贴板历史", "", historyShortcutRecorder, .history),
            ("翻译选中文字", "读取当前 App 中选中的文字并立即翻译。", translateShortcutRecorder, .translateSelection),
            ("显示翻译窗口", "只打开翻译窗口，查看上一次的翻译结果。", translatorShortcutRecorder, .showTranslator),
        ]
        for (title, detail, recorder, kind) in rows {
            recorder.target = self
            recorder.action = #selector(startShortcutRecording(_:))
            recorder.onShortcut = { [weak self] keyCode, modifiers in
                self?.saveShortcut(kind: kind, keyCode: keyCode, modifiers: modifiers)
            }
            section.addRow(title: title, detail: detail, accessory: recorder)
        }
        page.addSection(
            section, header: "全局快捷键",
            footer: "点击右侧按钮后按下新的组合键，需包含 ⌘、⌥、⌃、⇧ 中至少一个。翻译选中文字需要“辅助功能”权限。"
        )
        shortcutStatusLabel.textColor = .systemRed
        page.addPlain(shortcutStatusLabel)
        return page
    }

    private func makeGeneralPane() -> NSView {
        let page = SettingsPageView(title: "通用设置")

        loginItemSwitch.target = self
        loginItemSwitch.action = #selector(toggleLoginItem)
        let startup = SettingsSectionView()
        loginItemRow = startup.addRow(title: "开机自启动", detail: "", accessory: loginItemSwitch)
        page.addSection(startup, header: "启动")

        let app = SettingsSectionView()
        app.addRow(title: "版本与更新", detail: AppVersion.displayText, accessory: SettingsForm.button("检查更新", target: self, action: #selector(checkForUpdates)))
        app.addRow(title: "退出程序", detail: "停止后台记录并退出菜单栏进程。", accessory: SettingsForm.button("退出", target: self, action: #selector(quitApp)))
        page.addSection(app, header: "应用")
        return page
    }

    // MARK: - Refresh

    private func refresh() {
        maxItemsField.stringValue = "\(settings.maxHistoryItems)"
        historyShortcutRecorder.combo = settings.historyHotKey
        translateShortcutRecorder.combo = settings.translateSelectionHotKey
        translatorShortcutRecorder.combo = settings.showTranslatorHotKey
        refreshLoginItemState()
        refreshExcludedList()
        let count = (try? store.count()) ?? 0
        historyCountRow?.setDetail("当前本地历史：\(count) 条")
    }

    private func refreshLoginItemState() {
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItemSwitch.state = .on
            loginItemRow?.setDetail("已开启，登录 Mac 后自动启动并常驻菜单栏。")
        case .requiresApproval:
            loginItemSwitch.state = .off
            loginItemRow?.setDetail("需要在 系统设置 > 通用 > 登录项 中允许 CVAssistant。", color: .systemOrange)
        default:
            loginItemSwitch.state = .off
            loginItemRow?.setDetail("登录 Mac 后自动启动 CVAssistant。")
        }
    }

    private func refreshExcludedList() {
        excludedSection.removeAllRows()
        for bundleID in settings.excludedBundleIDs {
            let remove = SettingsForm.button("移除", target: self, action: #selector(removeExcludedApp(_:)))
            remove.controlSize = .small
            remove.identifier = NSUserInterfaceItemIdentifier(bundleID)
            let row = SettingsRowView(
                title: displayName(forBundleID: bundleID), detail: bundleID,
                accessory: remove, icon: appIcon(forBundleID: bundleID)
            )
            excludedSection.addRow(row)
        }
        let count = settings.excludedBundleIDs.count
        excludedSection.addRow(
            title: count == 0 ? "暂无排除 App" : "已排除 \(count) 个 App",
            accessory: SettingsForm.button("添加 App…", target: self, action: #selector(chooseExcludedApp))
        )
    }

    private func appIcon(forBundleID bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSImage(systemSymbolName: "app", accessibilityDescription: nil)
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 24, height: 24)
        return icon
    }

    // MARK: - Actions

    @objc private func saveMaxItems() {
        let value = Int(maxItemsField.stringValue) ?? settings.maxHistoryItems
        settings.maxHistoryItems = value
        refresh()
    }

    @objc private func toggleLoginItem() {
        let shouldEnable = loginItemSwitch.state == .on
        do {
            if shouldEnable {
                if SMAppService.mainApp.status == .requiresApproval {
                    showLoginItemRequiresApproval()
                } else if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            refreshLoginItemState()
        } catch {
            refreshLoginItemState()
            showLoginItemError(error, enabling: shouldEnable)
        }
    }

    private func showLoginItemRequiresApproval() {
        let alert = NSAlert()
        alert.messageText = "需要批准开机自启动"
        alert.informativeText = "请打开系统设置 > 通用 > 登录项，在“允许在后台”或登录项列表中允许 CVAssistant。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    private func showLoginItemError(_ error: Error, enabling: Bool) {
        let alert = NSAlert()
        alert.messageText = enabling ? "开机自启动开启失败" : "开机自启动关闭失败"
        alert.informativeText = "\(error.localizedDescription)\n\n如果应用还没有拖到“应用程序”文件夹，请先完成安装后再开启。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    @objc private func quitApp() {
        onQuit()
    }

    @objc private func checkForUpdates() {
        onCheckUpdates()
    }

    @objc private func startShortcutRecording(_ sender: ShortcutRecorderButton) {
        refresh()
        shortcutStatusLabel.stringValue = ""
        sender.startRecording()
        window?.makeFirstResponder(sender)
    }

    private func saveShortcut(kind: ShortcutKind, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        let carbonModifiers = carbonModifierFlags(from: modifiers)
        guard carbonModifiers != 0 else {
            shortcutStatusLabel.stringValue = "快捷键需要包含至少一个修饰键。"
            refresh()
            return
        }
        let combo = HotKeyCombo(keyCode: Int(keyCode), modifiers: Int(carbonModifiers))
        let others: [ShortcutKind: HotKeyCombo] = [
            .history: settings.historyHotKey,
            .translateSelection: settings.translateSelectionHotKey,
            .showTranslator: settings.showTranslatorHotKey,
        ].filter { $0.key != kind }
        guard !others.values.contains(combo) else {
            shortcutStatusLabel.stringValue = "\(shortcutDescription(combo)) 已被其它功能使用。"
            refresh()
            return
        }

        switch kind {
        case .history:
            settings.hotKeyCode = combo.keyCode
            settings.hotKeyModifiers = combo.modifiers
        case .translateSelection:
            settings.translateSelectionHotKey = combo
        case .showTranslator:
            settings.showTranslatorHotKey = combo
        }
        NotificationCenter.default.post(name: .cvAssistantHotKeyChanged, object: nil)
        refresh()
    }

    @objc private func chooseExcludedApp() {
        let panel = NSOpenPanel()
        panel.title = "选择要排除的 App"
        panel.message = "请选择一个或多个 App。被排除 App 中复制的内容不会进入剪贴板历史。"
        panel.prompt = "排除"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowsOtherFileTypes = false
        if let appType = UTType(filenameExtension: "app") {
            panel.allowedContentTypes = [appType]
        }

        guard panel.runModal() == .OK else { return }

        let ownBundleID = Bundle.main.bundleIdentifier
        for url in panel.urls {
            guard let bundle = Bundle(url: url),
                  let bundleID = bundle.bundleIdentifier,
                  bundleID != ownBundleID,
                  !settings.excludedBundleIDs.contains(bundleID)
            else { continue }
            settings.addExcludedBundleID(bundleID)
        }
        refresh()
    }

    @objc private func removeExcludedApp(_ sender: NSButton) {
        guard let bundleID = sender.identifier?.rawValue else { return }
        settings.removeExcludedBundleID(bundleID)
        refresh()
    }

    // MARK: - Helpers

    private func displayName(forBundleID bundleID: String) -> String {
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            return app.localizedName ?? bundleID
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url.deletingPathExtension().lastPathComponent
        }
        return bundleID
    }

    private func appName(for bundle: Bundle, fallbackURL: URL) -> String {
        if let displayName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
           !displayName.isEmpty {
            return displayName
        }
        if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
           !name.isEmpty {
            return name
        }
        return fallbackURL.deletingPathExtension().lastPathComponent
    }

    private func shortcutDescription(_ combo: HotKeyCombo) -> String {
        shortcutDescription(keyCode: combo.keyCode, modifiers: combo.modifiers)
    }

    private func shortcutDescription(keyCode: Int, modifiers: Int) -> String {
        var parts: [String] = []
        if modifiers & Int(cmdKey) != 0 { parts.append("Command") }
        if modifiers & Int(optionKey) != 0 { parts.append("Option") }
        if modifiers & Int(controlKey) != 0 { parts.append("Control") }
        if modifiers & Int(shiftKey) != 0 { parts.append("Shift") }
        parts.append(keyName(for: keyCode))
        return parts.joined(separator: " + ")
    }

    private func carbonModifierFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    private func keyName(for keyCode: Int) -> String {
        ShortcutKeyNames.name(for: keyCode)
    }
}

/// 显示快捷键（⌃⌥⇧⌘ + 键名），点击后录入新的组合键。
private final class ShortcutRecorderButton: NSButton {
    var onShortcut: ((UInt16, NSEvent.ModifierFlags) -> Void)?
    var combo: HotKeyCombo? {
        didSet { if !recording { updateTitle() } }
    }
    private var recording = false

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 160).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    func startRecording() {
        recording = true
        title = "请按快捷键…"
        contentTintColor = .controlAccentColor
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        recording = false
        contentTintColor = nil
        if event.keyCode == 53 {
            updateTitle()
            return
        }
        onShortcut?(event.keyCode, event.modifierFlags)
    }

    override func resignFirstResponder() -> Bool {
        if recording {
            recording = false
            contentTintColor = nil
            updateTitle()
        }
        return super.resignFirstResponder()
    }

    private func updateTitle() {
        guard let combo else { title = "未设置"; return }
        var symbols = ""
        if combo.modifiers & Int(controlKey) != 0 { symbols += "⌃" }
        if combo.modifiers & Int(optionKey) != 0 { symbols += "⌥" }
        if combo.modifiers & Int(shiftKey) != 0 { symbols += "⇧" }
        if combo.modifiers & Int(cmdKey) != 0 { symbols += "⌘" }
        title = symbols + " " + (ShortcutKeyNames.name(for: combo.keyCode))
    }
}

enum ShortcutKeyNames {
    static func name(for keyCode: Int) -> String {
        names[keyCode] ?? "Key \(keyCode)"
    }

    private static let names: [Int: String] = [
        Int(kVK_ANSI_A): "A",
        Int(kVK_ANSI_B): "B",
        Int(kVK_ANSI_C): "C",
        Int(kVK_ANSI_D): "D",
        Int(kVK_ANSI_E): "E",
        Int(kVK_ANSI_F): "F",
        Int(kVK_ANSI_G): "G",
        Int(kVK_ANSI_H): "H",
        Int(kVK_ANSI_I): "I",
        Int(kVK_ANSI_J): "J",
        Int(kVK_ANSI_K): "K",
        Int(kVK_ANSI_L): "L",
        Int(kVK_ANSI_M): "M",
        Int(kVK_ANSI_N): "N",
        Int(kVK_ANSI_O): "O",
        Int(kVK_ANSI_P): "P",
        Int(kVK_ANSI_Q): "Q",
        Int(kVK_ANSI_R): "R",
        Int(kVK_ANSI_S): "S",
        Int(kVK_ANSI_T): "T",
        Int(kVK_ANSI_U): "U",
        Int(kVK_ANSI_V): "V",
        Int(kVK_ANSI_W): "W",
        Int(kVK_ANSI_X): "X",
        Int(kVK_ANSI_Y): "Y",
        Int(kVK_ANSI_Z): "Z",
        Int(kVK_ANSI_0): "0", Int(kVK_ANSI_1): "1", Int(kVK_ANSI_2): "2", Int(kVK_ANSI_3): "3",
        Int(kVK_ANSI_4): "4", Int(kVK_ANSI_5): "5", Int(kVK_ANSI_6): "6", Int(kVK_ANSI_7): "7",
        Int(kVK_ANSI_8): "8", Int(kVK_ANSI_9): "9", Int(kVK_Space): "Space", Int(kVK_Return): "↩",
        Int(kVK_ANSI_Comma): ",", Int(kVK_ANSI_Period): ".", Int(kVK_ANSI_Slash): "/",
        Int(kVK_ANSI_Semicolon): ";", Int(kVK_ANSI_Quote): "'", Int(kVK_ANSI_LeftBracket): "[",
        Int(kVK_ANSI_RightBracket): "]", Int(kVK_ANSI_Minus): "-", Int(kVK_ANSI_Equal): "=",
        Int(kVK_ANSI_Grave): "`", Int(kVK_ANSI_Backslash): "\\",
    ]
}
