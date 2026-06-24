import AppKit
import CVAssistantCore

final class HistoryWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let store: HistoryStore
    private let settings: AppSettings
    private var items: [ClipboardItem] = []

    private let searchField = NSSearchField()
    private let tableView = KeyHandlingTableView()
    private let statusLabel = NSTextField(labelWithString: "")

    init(store: HistoryStore, settings: AppSettings) {
        self.store = store
        self.settings = settings

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "剪贴板历史"
        window.center()
        super.init(window: window)
        buildUI()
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
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(root)

        searchField.placeholderString = "搜索文本、链接或来源 App"
        searchField.delegate = self
        root.addArrangedSubview(searchField)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.documentView = tableView
        tableView.headerView = nil
        tableView.delegate = self
        tableView.dataSource = self
        tableView.doubleAction = #selector(copySelectedItem)
        tableView.target = self
        tableView.onReturn = { [weak self] in self?.copySelectedItem() }
        tableView.onDelete = { [weak self] in self?.deleteSelectedItem() }
        tableView.onEscape = { [weak self] in self?.window?.orderOut(nil) }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        root.addArrangedSubview(scrollView)

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.spacing = 8
        footer.alignment = .centerY

        let copyButton = NSButton(title: "复制", target: self, action: #selector(copySelectedItem))
        let favoriteButton = NSButton(title: "收藏/取消", target: self, action: #selector(toggleFavorite))
        let deleteButton = NSButton(title: "删除", target: self, action: #selector(deleteSelectedItem))
        let clearButton = NSButton(title: "清空", target: self, action: #selector(clearAllItems))

        footer.addArrangedSubview(statusLabel)
        footer.addArrangedSubview(NSView())
        footer.addArrangedSubview(copyButton)
        footer.addArrangedSubview(favoriteButton)
        footer.addArrangedSubview(deleteButton)
        footer.addArrangedSubview(clearButton)
        root.addArrangedSubview(footer)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 320)
        ])
    }

    func controlTextDidChange(_ obj: Notification) {
        reload()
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
        historyCell.configure(with: item)
        return historyCell
    }

    private func reload() {
        do {
            items = try store.query(searchText: searchField.stringValue, limit: settings.maxHistoryItems)
            tableView.reloadData()
            if !items.isEmpty, tableView.selectedRow < 0 {
                tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            }
            let pauseText = settings.isRecordingPaused ? "，记录已暂停" : ""
            statusLabel.stringValue = "\(items.count) 条记录\(pauseText)，iCloud 同步未开启"
        } catch {
            statusLabel.stringValue = "读取历史失败"
        }
    }

    @objc private func copySelectedItem() {
        guard let item = selectedItem else { return }
        NotificationCenter.default.post(name: .cvAssistantSuppressClipboardHash, object: item.contentHash)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.fullText, forType: .string)
        try? store.incrementUseCount(id: item.id)
        window?.orderOut(nil)
    }

    @objc private func deleteSelectedItem() {
        guard let item = selectedItem else { return }
        do {
            try store.deleteItem(id: item.id)
            reload()
        } catch {
            statusLabel.stringValue = "删除失败"
        }
    }

    @objc private func toggleFavorite() {
        guard let item = selectedItem else { return }
        do {
            try store.setFavorite(id: item.id, isFavorite: !item.isFavorite)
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

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        buildUI()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func buildUI() {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 12
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.spacing = 4
        textStack.alignment = .leading

        titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        titleLabel.alignment = .left
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 2
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        metaLabel.font = .systemFont(ofSize: 12)
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.alignment = .left
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.alignment = .right
        timeLabel.lineBreakMode = .byTruncatingTail
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(metaLabel)
        row.addArrangedSubview(textStack)
        row.addArrangedSubview(timeLabel)

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            row.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
            textStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 120)
        ])
    }

    func configure(with item: ClipboardItem) {
        titleLabel.stringValue = item.previewText.isEmpty ? "空内容" : item.previewText
        let typeText = item.contentType == .url ? "链接" : "文本"
        let source = item.sourceAppName ?? "未知来源"
        let favorite = item.isFavorite ? " · 已收藏" : ""
        metaLabel.stringValue = "\(typeText) · \(source)\(favorite)"
        timeLabel.stringValue = Self.relativeDate(item.createdAt)
        setAccessibilityLabel("\(typeText)，\(item.previewText)，来源 \(source)，\(Self.relativeDate(item.createdAt))")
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
    var onDelete: (() -> Void)?
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36:
            onReturn?()
        case 51:
            onDelete?()
        case 53:
            onEscape?()
        default:
            super.keyDown(with: event)
        }
    }
}
