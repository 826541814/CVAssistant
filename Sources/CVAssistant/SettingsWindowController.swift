import AppKit
import Carbon
import CVAssistantCore
import ServiceManagement
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static let frameStoreName = "settings"
    private let settings: AppSettings
    private let store: HistoryStore
    private let onQuit: () -> Void
    private let loginItemCheckbox = NSButton(checkboxWithTitle: "开机自启动", target: nil, action: nil)
    private let maxItemsField = NSTextField()
    private let shortcutRecorder = ShortcutRecorderButton()
    private let excludedLabel = NSTextField(labelWithString: "")
    private let excludedListStack = NSStackView()
    private let excludedDocumentView = NSView()
    private let excludedScrollView = NSScrollView()
    private let statusLabel = NSTextField(labelWithString: "")

    init(settings: AppSettings, store: HistoryStore, onQuit: @escaping () -> Void = { NSApp.terminate(nil) }) {
        self.settings = settings
        self.store = store
        self.onQuit = onQuit
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 480),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "CVAssistant 设置"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 400)
        WindowFrameStore.restore(window, named: Self.frameStoreName)
        super.init(window: window)
        window.delegate = self
        buildUI()
        refresh()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func showWindow(_ sender: Any?) {
        refresh()
        super.showWindow(sender)
    }

    func windowDidMove(_ notification: Notification) {
        saveWindowFrame()
    }

    func windowDidResize(_ notification: Notification) {
        saveWindowFrame()
    }

    func windowWillClose(_ notification: Notification) {
        saveWindowFrame()
    }

    private func saveWindowFrame() {
        guard let window else { return }
        WindowFrameStore.save(window, named: Self.frameStoreName)
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(root)

        let title = NSTextField(labelWithString: "通用")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        root.addArrangedSubview(title)

        let appRow = NSStackView()
        appRow.orientation = .horizontal
        appRow.spacing = 10
        appRow.alignment = .centerY
        loginItemCheckbox.target = self
        loginItemCheckbox.action = #selector(toggleLoginItem)
        loginItemCheckbox.allowsMixedState = true
        appRow.addArrangedSubview(loginItemCheckbox)

        let appRowSpacer = NSView()
        appRowSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        appRowSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        appRow.addArrangedSubview(appRowSpacer)

        let quitButton = NSButton(title: "退出程序", target: self, action: #selector(quitApp))
        quitButton.bezelStyle = .rounded
        appRow.addArrangedSubview(quitButton)
        root.addArrangedSubview(appRow)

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
        root.addArrangedSubview(row)

        let shortcut = NSTextField(labelWithString: "默认呼出快捷键：Command + Shift + C")
        shortcut.textColor = .secondaryLabelColor
        root.addArrangedSubview(shortcut)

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
        root.addArrangedSubview(shortcutRow)

        let privacyRow = NSStackView()
        privacyRow.orientation = .horizontal
        privacyRow.spacing = 10
        privacyRow.alignment = .centerY
        let excludeButton = NSButton(title: "选择要排除的 App...", target: self, action: #selector(chooseExcludedApp))
        privacyRow.addArrangedSubview(excludeButton)
        privacyRow.addArrangedSubview(excludedLabel)
        root.addArrangedSubview(privacyRow)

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
        root.addArrangedSubview(excludedScrollView)

        let sync = NSTextField(labelWithString: "iCloud 同步：未开启。本机可用版本先保留本地历史。")
        sync.textColor = .secondaryLabelColor
        root.addArrangedSubview(sync)

        let privacy = NSTextField(labelWithString: "隐私：日志不会记录剪贴板正文；可从菜单栏暂停记录或清空历史。")
        privacy.textColor = .secondaryLabelColor
        privacy.maximumNumberOfLines = 0
        root.addArrangedSubview(privacy)

        root.addArrangedSubview(statusLabel)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor),
            excludedScrollView.heightAnchor.constraint(equalToConstant: 120),
            excludedDocumentView.widthAnchor.constraint(equalTo: excludedScrollView.contentView.widthAnchor),
            excludedListStack.leadingAnchor.constraint(equalTo: excludedDocumentView.leadingAnchor, constant: 8),
            excludedListStack.trailingAnchor.constraint(equalTo: excludedDocumentView.trailingAnchor, constant: -8),
            excludedListStack.topAnchor.constraint(equalTo: excludedDocumentView.topAnchor),
            excludedListStack.bottomAnchor.constraint(equalTo: excludedDocumentView.bottomAnchor),
            excludedListStack.widthAnchor.constraint(equalTo: excludedDocumentView.widthAnchor, constant: -16)
        ])
    }

    private func refresh() {
        maxItemsField.stringValue = "\(settings.maxHistoryItems)"
        shortcutRecorder.title = shortcutDescription(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
        refreshLoginItemState()
        refreshExcludedList()
        let count = (try? store.count()) ?? 0
        statusLabel.stringValue = "当前本地历史：\(count) 条"
    }

    private func refreshLoginItemState() {
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItemCheckbox.state = .on
            loginItemCheckbox.toolTip = "CVAssistant 会在你登录 Mac 后自动启动"
        case .requiresApproval:
            loginItemCheckbox.state = .mixed
            loginItemCheckbox.toolTip = "需要在系统设置中批准 CVAssistant 登录项"
        default:
            loginItemCheckbox.state = .off
            loginItemCheckbox.toolTip = "登录 Mac 后不自动启动 CVAssistant"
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

    @objc private func saveMaxItems() {
        let value = Int(maxItemsField.stringValue) ?? settings.maxHistoryItems
        settings.maxHistoryItems = value
        maxItemsField.stringValue = "\(settings.maxHistoryItems)"
        statusLabel.stringValue = "已保存，最多保留 \(settings.maxHistoryItems) 条历史"
    }

    @objc private func toggleLoginItem() {
        let shouldEnable = loginItemCheckbox.state == .on
        do {
            if shouldEnable {
                try SMAppService.mainApp.register()
                statusLabel.stringValue = "已开启开机自启动"
            } else {
                try SMAppService.mainApp.unregister()
                statusLabel.stringValue = "已关闭开机自启动"
            }
            refreshLoginItemState()
        } catch {
            refreshLoginItemState()
            statusLabel.stringValue = "开机自启动设置失败：\(error.localizedDescription)"
        }
    }

    @objc private func quitApp() {
        onQuit()
    }

    @objc private func startShortcutRecording() {
        shortcutRecorder.startRecording()
        window?.makeFirstResponder(shortcutRecorder)
    }

    private func saveShortcut(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        let carbonModifiers = carbonModifierFlags(from: modifiers)
        guard carbonModifiers != 0 else {
            statusLabel.stringValue = "快捷键至少需要一个修饰键"
            refresh()
            return
        }
        settings.hotKeyCode = Int(keyCode)
        settings.hotKeyModifiers = Int(carbonModifiers)
        NotificationCenter.default.post(name: .cvAssistantHotKeyChanged, object: nil)
        refresh()
        statusLabel.stringValue = "快捷键已更新"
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

        guard panel.runModal() == .OK else {
            return
        }

        let ownBundleID = Bundle.main.bundleIdentifier
        var addedNames: [String] = []
        var skippedCount = 0
        for url in panel.urls {
            guard let bundle = Bundle(url: url),
                  let bundleID = bundle.bundleIdentifier,
                  bundleID != ownBundleID,
                  !settings.excludedBundleIDs.contains(bundleID)
            else {
                skippedCount += 1
                continue
            }

            settings.addExcludedBundleID(bundleID)
            addedNames.append(appName(for: bundle, fallbackURL: url))
        }

        refresh()
        if addedNames.isEmpty {
            statusLabel.stringValue = skippedCount > 0 ? "未添加新排除项，所选 App 可能已在列表中" : "未添加排除项"
        } else if addedNames.count == 1 {
            statusLabel.stringValue = "已排除：\(addedNames[0])"
        } else {
            statusLabel.stringValue = "已排除 \(addedNames.count) 个 App"
        }
    }

    @objc private func removeExcludedApp(_ sender: NSButton) {
        guard let bundleID = sender.identifier?.rawValue else { return }
        let name = displayName(forBundleID: bundleID)
        settings.removeExcludedBundleID(bundleID)
        refresh()
        statusLabel.stringValue = "已取消排除：\(name)"
    }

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
        Int(kVK_ANSI_Z): "Z"
    ]
}

private final class ShortcutRecorderButton: NSButton {
    var onShortcut: ((UInt16, NSEvent.ModifierFlags) -> Void)?
    private var recording = false

    func startRecording() {
        recording = true
        title = "请按新的快捷键..."
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        recording = false
        onShortcut?(event.keyCode, event.modifierFlags)
    }
}
