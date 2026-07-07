import AppKit
import Carbon
import CVAssistantCore
import ServiceManagement
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let frameStoreName = "settings"
    private let settings: AppSettings
    private let store: HistoryStore
    private let onCheckUpdates: () -> Void
    private let onQuit: () -> Void

    private let loginItemCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let loginItemStatusLabel = NSTextField(labelWithString: "")
    private let maxItemsField = NSTextField()
    private let shortcutRecorder = ShortcutRecorderButton()
    private let excludedLabel = NSTextField(labelWithString: "")
    private let historyCountLabel = NSTextField(labelWithString: "")
    private let excludedListStack = NSStackView()
    private let excludedDocumentView = NSView()
    private let excludedScrollView = NSScrollView()

    private let splitViewController = NSSplitViewController()
    private let sidebarTableView = NSTableView()
    private var detailContainer = NSView()

    private struct Section {
        let title: String
        let icon: String
    }

    private let sections: [Section] = [
        Section(title: "通用", icon: "gear"),
        Section(title: "历史", icon: "clock"),
        Section(title: "快捷键", icon: "keyboard"),
        Section(title: "隐私", icon: "lock.shield"),
    ]

    init(
        settings: AppSettings,
        store: HistoryStore,
        onCheckUpdates: @escaping () -> Void = {},
        onQuit: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.settings = settings
        self.store = store
        self.onCheckUpdates = onCheckUpdates
        self.onQuit = onQuit
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 460),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "通用 — CVAssistant 设置"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 620, height: 460)
        WindowFrameStore.restore(window, named: Self.frameStoreName)
        super.init(window: window)
        window.delegate = self
        buildUI()
        refresh()
    }

    required init?(coder: NSCoder) { nil }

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

        // Sidebar
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: makeSidebarViewController())
        sidebarItem.minimumThickness = 160
        sidebarItem.maximumThickness = 220

        // Detail
        let detailVC = NSViewController()
        detailContainer = NSView()
        detailContainer.translatesAutoresizingMaskIntoConstraints = false
        detailVC.view = detailContainer
        let detailItem = NSSplitViewItem(viewController: detailVC)
        detailItem.minimumThickness = 400

        splitViewController.addSplitViewItem(sidebarItem)
        splitViewController.addSplitViewItem(detailItem)

        window.contentViewController = splitViewController

        // Select first row
        sidebarTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        showDetail(at: 0)
    }

    private func makeSidebarViewController() -> NSViewController {
        let vc = NSViewController()
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SidebarColumn"))
        column.title = ""
        sidebarTableView.addTableColumn(column)
        sidebarTableView.headerView = nil
        sidebarTableView.style = .sourceList
        sidebarTableView.rowHeight = 32
        sidebarTableView.dataSource = self
        sidebarTableView.delegate = self
        sidebarTableView.selectionHighlightStyle = .regular

        scrollView.documentView = sidebarTableView
        vc.view = scrollView
        return vc
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cellID = NSUserInterfaceItemIdentifier("SidebarCell")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: cellID, owner: nil) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = cellID

            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(imageView)
            cell.imageView = imageView

            let textField = NSTextField(labelWithString: "")
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.font = .systemFont(ofSize: 13)
            cell.addSubview(textField)
            cell.textField = textField

            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 18),
                imageView.heightAnchor.constraint(equalToConstant: 18),
                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                textField.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }

        let section = sections[row]
        cell.textField?.stringValue = section.title
        cell.imageView?.image = NSImage(systemSymbolName: section.icon, accessibilityDescription: section.title)
        cell.imageView?.contentTintColor = .controlAccentColor
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebarTableView.selectedRow
        guard row >= 0 else { return }
        showDetail(at: row)
    }

    // MARK: - Detail Panes

    private func showDetail(at index: Int) {
        // Update window title
        window?.title = "\(sections[index].title) — CVAssistant 设置"

        // Remove old detail content
        detailContainer.subviews.forEach { $0.removeFromSuperview() }

        let pane: NSView
        switch index {
        case 0: pane = makeGeneralPane()
        case 1: pane = makeHistoryPane()
        case 2: pane = makeShortcutPane()
        case 3: pane = makePrivacyPane()
        default: return
        }

        pane.translatesAutoresizingMaskIntoConstraints = false
        detailContainer.addSubview(pane)
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo: detailContainer.topAnchor),
            pane.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            pane.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor),
            pane.bottomAnchor.constraint(lessThanOrEqualTo: detailContainer.bottomAnchor),
        ])
    }

    private func makePaneStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func makeGeneralPane() -> NSView {
        let stack = makePaneStack()

        stack.addArrangedSubview(makeSectionTitle("启动"))

        loginItemCheckbox.target = self
        loginItemCheckbox.action = #selector(toggleLoginItem)
        loginItemCheckbox.allowsMixedState = false
        loginItemCheckbox.setAccessibilityLabel("开机自启动")
        loginItemStatusLabel.font = .systemFont(ofSize: 12)
        loginItemStatusLabel.textColor = .secondaryLabelColor

        let startupGroup = makeGroupStack()
        addSettingRow(to: startupGroup,
            title: "开机自启动",
            detail: "登录 Mac 后自动启动 CVAssistant，并常驻菜单栏记录剪贴板。",
            control: loginItemCheckbox
        )
        startupGroup.addArrangedSubview(loginItemStatusLabel)
        stack.addArrangedSubview(startupGroup)
        startupGroup.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -(stack.edgeInsets.left + stack.edgeInsets.right)).isActive = true

        stack.addArrangedSubview(makeSeparator())

        stack.addArrangedSubview(makeSectionTitle("应用"))

        let appGroup = makeGroupStack()

        let updateButton = NSButton(title: "检查更新", target: self, action: #selector(checkForUpdates))
        updateButton.bezelStyle = .rounded
        addSettingRow(to: appGroup,
            title: "版本与更新",
            detail: "\(AppVersion.displayText)。手动检查 GitHub Release 是否有新版。",
            control: updateButton
        )

        let quitButton = NSButton(title: "退出程序", target: self, action: #selector(quitApp))
        quitButton.bezelStyle = .rounded
        addSettingRow(to: appGroup,
            title: "退出程序",
            detail: "停止后台记录并退出菜单栏进程；下次需要从应用程序重新打开。",
            control: quitButton
        )

        stack.addArrangedSubview(appGroup)
        appGroup.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -(stack.edgeInsets.left + stack.edgeInsets.right)).isActive = true

        return stack
    }

    private func makeHistoryPane() -> NSView {
        let stack = makePaneStack()

        stack.addArrangedSubview(makeSectionTitle("历史记录"))

        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 10
        row.alignment = .centerY
        row.addArrangedSubview(NSTextField(labelWithString: "最大历史条数"))

        maxItemsField.alignment = .right
        maxItemsField.placeholderString = "500"
        maxItemsField.target = self
        maxItemsField.action = #selector(saveMaxItems)
        maxItemsField.widthAnchor.constraint(equalToConstant: 90).isActive = true
        row.addArrangedSubview(maxItemsField)

        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveMaxItems))
        row.addArrangedSubview(saveButton)
        stack.addArrangedSubview(row)

        stack.addArrangedSubview(makeDescription("建议保留 500 条左右。降低上限后，旧的非收藏记录会按保留策略清理。"))

        historyCountLabel.textColor = .secondaryLabelColor
        historyCountLabel.font = .systemFont(ofSize: 12)
        stack.addArrangedSubview(historyCountLabel)

        return stack
    }

    private func makeShortcutPane() -> NSView {
        let stack = makePaneStack()

        stack.addArrangedSubview(makeSectionTitle("呼出历史窗口"))
        stack.addArrangedSubview(makeDescription("默认呼出快捷键：Command + Shift + C"))

        let shortcutRow = NSStackView()
        shortcutRow.orientation = .horizontal
        shortcutRow.spacing = 10
        shortcutRow.alignment = .centerY
        shortcutRow.addArrangedSubview(NSTextField(labelWithString: "自定义快捷键"))
        shortcutRecorder.target = self
        shortcutRecorder.action = #selector(startShortcutRecording)
        shortcutRecorder.onShortcut = { [weak self] keyCode, modifiers in
            self?.saveShortcut(keyCode: keyCode, modifiers: modifiers)
        }
        shortcutRow.addArrangedSubview(shortcutRecorder)
        stack.addArrangedSubview(shortcutRow)

        return stack
    }

    private func makePrivacyPane() -> NSView {
        let stack = makePaneStack()

        stack.addArrangedSubview(makeSectionTitle("排除 App"))
        stack.addArrangedSubview(makeDescription("被排除 App 中复制的内容不会进入剪贴板历史。适合密码管理器、银行、企业内网工具等敏感应用。"))

        let privacyRow = NSStackView()
        privacyRow.orientation = .horizontal
        privacyRow.spacing = 10
        privacyRow.alignment = .centerY
        let excludeButton = NSButton(title: "选择要排除的 App...", target: self, action: #selector(chooseExcludedApp))
        privacyRow.addArrangedSubview(excludeButton)
        privacyRow.addArrangedSubview(excludedLabel)
        stack.addArrangedSubview(privacyRow)

        excludedListStack.orientation = .vertical
        excludedListStack.spacing = 6
        excludedListStack.alignment = .leading
        excludedListStack.edgeInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        excludedListStack.translatesAutoresizingMaskIntoConstraints = false

        excludedDocumentView.translatesAutoresizingMaskIntoConstraints = false
        excludedDocumentView.addSubview(excludedListStack)

        excludedScrollView.borderType = .lineBorder
        excludedScrollView.hasVerticalScroller = true
        excludedScrollView.autohidesScrollers = true
        excludedScrollView.documentView = excludedDocumentView
        excludedScrollView.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(excludedScrollView)

        stack.addArrangedSubview(makeSeparator())
        stack.addArrangedSubview(makeSectionTitle("隐私说明"))
        stack.addArrangedSubview(makeDescription("日志不会记录剪贴板正文；可从菜单栏暂停记录或清空历史。"))

        excludedScrollView.heightAnchor.constraint(equalToConstant: 160).isActive = true

        NSLayoutConstraint.activate([
            excludedDocumentView.widthAnchor.constraint(equalTo: excludedScrollView.contentView.widthAnchor),
            excludedListStack.leadingAnchor.constraint(equalTo: excludedDocumentView.leadingAnchor, constant: 8),
            excludedListStack.trailingAnchor.constraint(equalTo: excludedDocumentView.trailingAnchor, constant: -8),
            excludedListStack.topAnchor.constraint(equalTo: excludedDocumentView.topAnchor),
            excludedListStack.bottomAnchor.constraint(equalTo: excludedDocumentView.bottomAnchor),
            excludedListStack.widthAnchor.constraint(equalTo: excludedDocumentView.widthAnchor, constant: -16),
        ])

        return stack
    }

    // MARK: - UI Helpers

    private func makeSectionTitle(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func makeDescription(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private func makeSeparator() -> NSBox {
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return separator
    }

    private func makeGroupStack() -> NSStackView {
        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 12
        group.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
        group.translatesAutoresizingMaskIntoConstraints = false
        return group
    }

    private func addSettingRow(to group: NSStackView, title: String, detail: String, control: NSView) {
        let row = makeSettingRow(title: title, detail: detail, control: control)
        group.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: group.widthAnchor, constant: -(group.edgeInsets.left + group.edgeInsets.right)).isActive = true
    }

    private func makeSettingRow(title: String, detail: String, control: NSView) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = makeSectionTitle(title)
        let detailLabel = makeDescription(detail)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(titleLabel)
        row.addSubview(detailLabel)
        row.addSubview(control)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: row.topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -12),

            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            detailLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -12),
            detailLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor),

            control.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        return row
    }

    // MARK: - Refresh

    private func refresh() {
        maxItemsField.stringValue = "\(settings.maxHistoryItems)"
        shortcutRecorder.title = shortcutDescription(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        refreshLoginItemState()
        refreshExcludedList()
        let count = (try? store.count()) ?? 0
        historyCountLabel.stringValue = "当前本地历史：\(count) 条"
    }

    private func refreshLoginItemState() {
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItemCheckbox.state = .on
            loginItemCheckbox.toolTip = "CVAssistant 会在你登录 Mac 后自动启动"
            loginItemStatusLabel.stringValue = "已开启。下次登录 Mac 后会自动启动。"
            loginItemStatusLabel.textColor = .secondaryLabelColor
        case .requiresApproval:
            loginItemCheckbox.state = .off
            loginItemCheckbox.toolTip = "需要在系统设置中批准 CVAssistant 登录项"
            loginItemStatusLabel.stringValue = "需要在系统设置 > 通用 > 登录项中允许 CVAssistant。"
            loginItemStatusLabel.textColor = .systemOrange
        default:
            loginItemCheckbox.state = .off
            loginItemCheckbox.toolTip = "登录 Mac 后不自动启动 CVAssistant"
            loginItemStatusLabel.stringValue = "未开启。"
            loginItemStatusLabel.textColor = .secondaryLabelColor
        }
    }

    private func refreshExcludedList() {
        let excludedBundleIDs = settings.excludedBundleIDs
        excludedLabel.stringValue = "已排除 \(excludedBundleIDs.count) 个 App"

        for view in excludedListStack.arrangedSubviews {
            excludedListStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        guard !excludedBundleIDs.isEmpty else {
            let emptyLabel = NSTextField(labelWithString: "暂无排除 App")
            emptyLabel.textColor = .secondaryLabelColor
            emptyLabel.font = .systemFont(ofSize: 12)
            excludedListStack.addArrangedSubview(emptyLabel)
            updateExcludedDocumentSize()
            return
        }

        for bundleID in excludedBundleIDs {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 8
            row.alignment = .centerY
            row.translatesAutoresizingMaskIntoConstraints = false

            let label = NSTextField(labelWithString: "\(displayName(forBundleID: bundleID))（\(bundleID)）")
            label.font = .systemFont(ofSize: 12)
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            row.addArrangedSubview(label)

            let removeButton = NSButton(title: "移除", target: self, action: #selector(removeExcludedApp))
            removeButton.identifier = NSUserInterfaceItemIdentifier(bundleID)
            removeButton.controlSize = .small
            removeButton.setContentHuggingPriority(.required, for: .horizontal)
            removeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(removeButton)

            excludedListStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: excludedListStack.widthAnchor).isActive = true
        }
        updateExcludedDocumentSize()
    }

    private func updateExcludedDocumentSize() {
        excludedListStack.layoutSubtreeIfNeeded()
        let width = max(1, excludedScrollView.contentView.bounds.width)
        let height = max(120, excludedListStack.fittingSize.height + 12)
        excludedDocumentView.frame = NSRect(x: 0, y: 0, width: width, height: height)
    }

    // MARK: - Actions

    @objc private func saveMaxItems() {
        let value = Int(maxItemsField.stringValue) ?? settings.maxHistoryItems
        settings.maxHistoryItems = value
        maxItemsField.stringValue = "\(settings.maxHistoryItems)"
    }

    @objc private func toggleLoginItem() {
        let shouldEnable = loginItemCheckbox.state == .on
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

    @objc private func startShortcutRecording() {
        shortcutRecorder.startRecording()
        window?.makeFirstResponder(shortcutRecorder)
    }

    private func saveShortcut(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        let carbonModifiers = carbonModifierFlags(from: modifiers)
        guard carbonModifiers != 0 else {
            refresh()
            return
        }
        settings.hotKeyCode = Int(keyCode)
        settings.hotKeyModifiers = Int(carbonModifiers)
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
        Self.keyNames[keyCode] ?? "Key \(keyCode)"
    }

    private static let keyNames: [Int: String] = [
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
    ]
}

private final class ShortcutRecorderButton: NSButton {
    var onShortcut: ((UInt16, NSEvent.ModifierFlags) -> Void)?
    private var recording = false

    func startRecording() {
        recording = true
        title = "请按新的快捷键..."
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        recording = false
        onShortcut?(event.keyCode, event.modifierFlags)
    }
}
