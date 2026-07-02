import AppKit
import CVAssistantCore

final class HistoryWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    private static let frameStoreName = "history"
    private let store: HistoryStore
    private let settings: AppSettings
    private var items: [ClipboardItem] = []
    private enum FilterMode: Int {
        case all = 0
        case favorites = 1
    }
    private var filterMode: FilterMode = .all

    private let searchField = NSSearchField()
    private let filterControl = NSSegmentedControl(labels: ["全部", "收藏"], trackingMode: .selectOne, target: nil, action: nil)
    private let tableView = KeyHandlingTableView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var lastDeletedItem: ClipboardItem?
    private var keyEventMonitor: Any?

    init(store: HistoryStore, settings: AppSettings) {
        self.store = store
        self.settings = settings

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 440),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "剪贴板历史"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 300, height: 320)
        WindowFrameStore.restore(window, named: Self.frameStoreName)
        super.init(window: window)
        window.delegate = self
        buildUI()
        updateCompactChrome()
        installKeyEventMonitor()
        refreshAndFocus()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func refreshAndFocus() {
        reload()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(searchField)
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 0
        root.edgeInsets = NSEdgeInsetsZero
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(root)

        filterControl.target = self
        filterControl.action = #selector(filterChanged)
        filterControl.selectedSegment = FilterMode.all.rawValue
        filterControl.setWidth(76, forSegment: FilterMode.all.rawValue)
        filterControl.setWidth(76, forSegment: FilterMode.favorites.rawValue)

        let titleBar = NSView()
        titleBar.translatesAutoresizingMaskIntoConstraints = false

        filterControl.translatesAutoresizingMaskIntoConstraints = false
        titleBar.addSubview(filterControl)

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .tertiaryLabelColor
        statusLabel.alignment = .right
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        titleBar.addSubview(statusLabel)
        root.addArrangedSubview(titleBar)

        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.documentView = tableView
        tableView.headerView = nil
        tableView.rowSizeStyle = .small
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.doubleAction = #selector(copySelectedItemAction)
        tableView.target = self
        tableView.onReturn = { [weak self] in self?.copySelectedItem(shouldClose: true) }
        tableView.onCopy = { [weak self] in self?.copySelectedItem(shouldClose: false) }
        tableView.onDelete = { [weak self] in self?.deleteSelectedItem() }
        tableView.onUndoDelete = { [weak self] in self?.undoDeleteSelectedItem() }
        tableView.onEscape = { [weak self] in self?.window?.orderOut(nil) }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        root.addArrangedSubview(scrollView)

        searchField.placeholderString = "搜索文本、链接或来源 App"
        searchField.controlSize = .small
        searchField.font = .systemFont(ofSize: 12)
        searchField.delegate = self
        let searchContainer = NSStackView()
        searchContainer.orientation = .horizontal
        searchContainer.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 8, right: 10)
        searchContainer.addArrangedSubview(searchField)
        root.addArrangedSubview(searchContainer)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            titleBar.heightAnchor.constraint(equalToConstant: 38),
            filterControl.centerXAnchor.constraint(equalTo: titleBar.centerXAnchor),
            filterControl.centerYAnchor.constraint(equalTo: titleBar.centerYAnchor, constant: 2),
            filterControl.widthAnchor.constraint(greaterThanOrEqualToConstant: 152),
            statusLabel.trailingAnchor.constraint(equalTo: titleBar.trailingAnchor, constant: -10),
            statusLabel.centerYAnchor.constraint(equalTo: titleBar.centerYAnchor, constant: 2),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: filterControl.trailingAnchor, constant: 8),
            statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 140),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 230)
        ])
    }

    func windowDidResize(_ notification: Notification) {
        updateCompactChrome()
        saveWindowFrame()
    }

    func windowDidMove(_ notification: Notification) {
        saveWindowFrame()
    }

    func windowWillClose(_ notification: Notification) {
        saveWindowFrame()
    }

    private func updateCompactChrome() {
        guard let width = window?.contentView?.bounds.width else { return }
        statusLabel.isHidden = width < 420
    }

    private func saveWindowFrame() {
        guard let window else { return }
        WindowFrameStore.save(window, named: Self.frameStoreName)
    }

    func controlTextDidChange(_ obj: Notification) {
        reload()
    }

    private func installKeyEventMonitor() {
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.handleSearchEditingShortcut(event) {
                return nil
            }
            if self.handleHistoryShortcut(event) {
                return nil
            }

            guard self.window?.isKeyWindow == true,
                  !self.isEditingText,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
                  event.charactersIgnoringModifiers?.lowercased() == "c",
                  self.selectedItem != nil
            else {
                return event
            }

            self.copySelectedItem(shouldClose: false)
            return nil
        }
    }

    private func handleHistoryShortcut(_ event: NSEvent) -> Bool {
        guard window?.isKeyWindow == true, !isEditingText else {
            return false
        }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            undoDeleteSelectedItem()
            return true
        }

        guard modifiers.isEmpty || modifiers == .numericPad else {
            return false
        }

        if event.keyCode == 51 || event.keyCode == 117 {
            deleteSelectedItem()
            return true
        }
        return false
    }

    private func handleSearchEditingShortcut(_ event: NSEvent) -> Bool {
        guard window?.isKeyWindow == true,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
              let key = event.charactersIgnoringModifiers?.lowercased(),
              let editor = window?.firstResponder as? NSTextView,
              let currentEditor = searchField.currentEditor(),
              editor === currentEditor
        else {
            return false
        }

        switch key {
        case "a":
            editor.selectAll(nil)
        case "c":
            editor.copy(nil)
        case "v":
            editor.paste(nil)
        case "x":
            editor.cut(nil)
        default:
            return false
        }
        return true
    }

    private var isEditingText: Bool {
        guard let firstResponder = window?.firstResponder else { return false }
        return firstResponder is NSTextView || firstResponder === searchField.currentEditor()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        62
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let identifier = NSUserInterfaceItemIdentifier("HistoryCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? HistoryCellView(identifier: identifier)
        guard let historyCell = cell as? HistoryCellView else { return cell }
        historyCell.configure(with: item) { [weak self] in
            self?.toggleFavoriteState(itemID: item.id, currentValue: item.isFavorite)
        }
        return historyCell
    }

    private func reload() {
        do {
            items = try store.query(
                searchText: searchField.stringValue,
                favoritesOnly: filterMode == .favorites,
                limit: settings.maxHistoryItems
            )
            tableView.reloadData()
            if !items.isEmpty, tableView.selectedRow < 0 {
                tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            }
            let pauseText = settings.isRecordingPaused ? "，记录已暂停" : ""
            let filterText = filterMode == .favorites ? "收藏" : "全部"
            statusLabel.stringValue = "\(filterText)：\(items.count) 条记录\(pauseText)，iCloud 同步未开启"
        } catch {
            statusLabel.stringValue = "读取历史失败"
        }
    }

    @objc private func filterChanged() {
        filterMode = FilterMode(rawValue: filterControl.selectedSegment) ?? .all
        reload()
    }

    @objc private func copySelectedItemAction() {
        copySelectedItem(shouldClose: true)
    }

    private func copySelectedItem(shouldClose: Bool) {
        guard let item = selectedItem else { return }
        NotificationCenter.default.post(name: .cvAssistantSuppressClipboardHash, object: item.contentHash)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.fullText, forType: .string)
        try? store.incrementUseCount(id: item.id)
        statusLabel.stringValue = "已复制选中内容"
        if shouldClose {
            window?.orderOut(nil)
        }
    }

    @objc private func deleteSelectedItem() {
        guard let item = selectedItem else { return }
        let selectedRow = tableView.selectedRow
        do {
            try store.deleteItem(id: item.id)
            lastDeletedItem = item
            reload()
            selectNearestRow(afterDeletingRow: selectedRow)
            statusLabel.stringValue = "已删除，按 Command+Z 可撤销"
        } catch {
            statusLabel.stringValue = "删除失败"
        }
    }

    private func undoDeleteSelectedItem() {
        guard let item = lastDeletedItem else {
            statusLabel.stringValue = "没有可撤销的删除"
            return
        }

        do {
            try store.restoreItem(item)
            lastDeletedItem = nil
            reload()
            selectItem(id: item.id)
            statusLabel.stringValue = "已撤销删除"
        } catch {
            statusLabel.stringValue = "撤销删除失败"
        }
    }

    private func selectNearestRow(afterDeletingRow row: Int) {
        guard !items.isEmpty else { return }
        let nextRow = min(max(row, 0), items.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: nextRow), byExtendingSelection: false)
    }

    private func selectItem(id: String) {
        guard let row = items.firstIndex(where: { $0.id == id }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    private func toggleFavoriteState(itemID: String, currentValue: Bool) {
        do {
            try store.setFavorite(id: itemID, isFavorite: !currentValue)
            reload()
        } catch {
            statusLabel.stringValue = "收藏状态更新失败"
        }
    }

    @objc private func clearAllItems() {
        let alert = NSAlert()
        alert.messageText = "清空剪贴板历史？"
        alert.informativeText = "此操作会删除本机保存的所有剪贴板历史。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try store.clearAll()
            reload()
        } catch {
            statusLabel.stringValue = "清空失败"
        }
    }

    private var selectedItem: ClipboardItem? {
        let row = tableView.selectedRow
        guard row >= 0, row < items.count else { return nil }
        return items[row]
    }
}

private final class HistoryCellView: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let favoriteButton = NSButton()
    private let textStack = NSStackView()
    private let rightContainer = NSView()
    private let actionStack = NSStackView()
    private var trackingAreaRef: NSTrackingArea?
    private var onFavorite: (() -> Void)?
    private var isFavorite = false

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        buildUI()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func buildUI() {
        textStack.orientation = .vertical
        textStack.spacing = 2
        textStack.alignment = .leading
        textStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textStack)

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.alignment = .left
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.maximumNumberOfLines = 3
        titleLabel.cell?.wraps = true
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.wantsLayer = true
        titleLabel.layer?.masksToBounds = true
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        metaLabel.font = .systemFont(ofSize: 10.5)
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.alignment = .left
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.alignment = .right
        timeLabel.lineBreakMode = .byTruncatingTail
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        favoriteButton.bezelStyle = .inline
        favoriteButton.isBordered = false
        favoriteButton.imagePosition = .imageOnly
        favoriteButton.target = self
        favoriteButton.action = #selector(favoriteClicked)
        favoriteButton.alphaValue = 0
        favoriteButton.isHidden = true
        favoriteButton.setContentHuggingPriority(.required, for: .horizontal)
        favoriteButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        rightContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rightContainer)

        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(metaLabel)
        actionStack.orientation = .vertical
        actionStack.spacing = 2
        actionStack.alignment = .trailing
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        actionStack.addArrangedSubview(timeLabel)
        actionStack.addArrangedSubview(favoriteButton)
        rightContainer.addSubview(actionStack)

        NSLayoutConstraint.activate([
            textStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            textStack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 4),
            textStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: rightContainer.leadingAnchor, constant: -8),
            textStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            titleLabel.heightAnchor.constraint(lessThanOrEqualToConstant: 42),
            rightContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            rightContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            rightContainer.widthAnchor.constraint(equalToConstant: 66),
            rightContainer.heightAnchor.constraint(equalToConstant: 40),
            actionStack.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            actionStack.topAnchor.constraint(equalTo: rightContainer.topAnchor),
            actionStack.bottomAnchor.constraint(lessThanOrEqualTo: rightContainer.bottomAnchor),
            timeLabel.widthAnchor.constraint(equalTo: rightContainer.widthAnchor),
            favoriteButton.widthAnchor.constraint(equalToConstant: 18),
            favoriteButton.heightAnchor.constraint(equalToConstant: 18)
        ])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        trackingAreaRef = trackingArea
    }

    override func mouseEntered(with event: NSEvent) {
        showFavoriteButton(true)
    }

    override func mouseExited(with event: NSEvent) {
        showFavoriteButton(false)
    }

    func configure(with item: ClipboardItem, onFavorite: @escaping () -> Void) {
        self.onFavorite = onFavorite
        isFavorite = item.isFavorite
        titleLabel.stringValue = Self.displayPreview(from: item.previewText)
        titleLabel.preferredMaxLayoutWidth = max(120, bounds.width - 90)
        let typeText = item.contentType == .url ? "链接" : "文本"
        let source = item.sourceAppName ?? "未知来源"
        let favorite = item.isFavorite ? " · 已收藏" : ""
        metaLabel.stringValue = "\(typeText) · \(source)\(favorite)"
        timeLabel.stringValue = Self.relativeDate(item.createdAt)
        favoriteButton.state = item.isFavorite ? .on : .off
        favoriteButton.image = NSImage(
            systemSymbolName: item.isFavorite ? "star.fill" : "star",
            accessibilityDescription: item.isFavorite ? "取消收藏" : "收藏"
        )
        showFavoriteButton(false)
        setAccessibilityLabel("\(typeText)，\(item.previewText)，来源 \(source)，\(Self.relativeDate(item.createdAt))")
    }

    @objc private func favoriteClicked() {
        onFavorite?()
    }

    private func showFavoriteButton(_ show: Bool) {
        favoriteButton.isHidden = !show
        favoriteButton.alphaValue = show ? 1 : 0
        timeLabel.alphaValue = 1
    }

    private static func displayPreview(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "空内容"
        }

        let lines = trimmed
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .components(separatedBy: .newlines)
        let preview = lines.prefix(3).joined(separator: "\n")
        return lines.count > 3 && !preview.hasSuffix("...") ? preview + "..." : preview
    }

    private static func relativeDate(_ date: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(date)))
        if seconds < 60 {
            return "刚刚"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes) 分钟前"
        }
        let hours = minutes / 60
        if hours < 24 {
            return "\(hours) 小时前"
        }
        let days = hours / 24
        if days < 30 {
            return "\(days) 天前"
        }
        let months = days / 30
        if months < 12 {
            return "\(months) 个月前"
        }
        return "\(days / 365) 年前"
    }
}

private final class KeyHandlingTableView: NSTableView {
    var onReturn: (() -> Void)?
    var onCopy: (() -> Void)?
    var onDelete: (() -> Void)?
    var onUndoDelete: (() -> Void)?
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c":
                onCopy?()
                return
            case "z":
                onUndoDelete?()
                return
            default:
                break
            }
        }

        switch event.keyCode {
        case 36:
            onReturn?()
        case 51, 117:
            onDelete?()
        case 53:
            onEscape?()
        default:
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let clickedRow = row(at: point)
        guard clickedRow >= 0 else {
            return nil
        }

        selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
        let menu = NSMenu()
        let deleteItem = NSMenuItem(title: "删除", action: #selector(deleteFromContextMenu), keyEquivalent: "")
        deleteItem.target = self
        menu.addItem(deleteItem)
        return menu
    }

    @objc private func deleteFromContextMenu() {
        onDelete?()
    }
}
