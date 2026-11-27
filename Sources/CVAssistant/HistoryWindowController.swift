import AppKit
import CVAssistantCore

final class HistoryWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    private static let frameStoreName = "history"
    private static let favoriteDragType = NSPasteboard.PasteboardType("com.cvassistant.favorite-item")
    private let store: HistoryStore
    private let settings: AppSettings
    private let onSettings: () -> Void
    /// 点击文本条目的翻译按钮时调用，参数是条目全文。
    var onTranslate: ((String) -> Void)?
    private var items: [ClipboardItem] = []
    private enum FilterMode: Int {
        case all = 0
        case favorites = 1
    }
    private enum ContentFilterMode: Int, CaseIterable {
        case all = 0
        case text = 1
        case link = 2
        case image = 3
        case file = 4

        var title: String {
            switch self {
            case .all:
                return "全部类型"
            case .text:
                return "文本"
            case .link:
                return "链接"
            case .image:
                return "图片"
            case .file:
                return "文件"
            }
        }

        var symbolName: String {
            switch self {
            case .all:
                return "square.grid.2x2"
            case .text:
                return "text.alignleft"
            case .link:
                return "link"
            case .image:
                return "photo"
            case .file:
                return "doc"
            }
        }
    }
    private var filterMode: FilterMode = .all
    private var favoriteGroupFilter: FavoriteGroupFilter = .all
    private var favoriteGroups: [FavoriteGroup] = []
    private lazy var groupBar = FavoriteGroupBar(dragType: Self.favoriteDragType)
    private var contentFilterMode: ContentFilterMode = .all

    private let searchField = NSSearchField()
    private let filterControl = NSSegmentedControl(labels: ["全部", "收藏"], trackingMode: .selectOne, target: nil, action: nil)
    private let contentFilterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let settingsButton = NSButton()
    private let tableView = KeyHandlingTableView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var lastDeletedItem: ClipboardItem?
    private var keyEventMonitor: Any?

    init(store: HistoryStore, settings: AppSettings, onSettings: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.onSettings = onSettings

        let window = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 440))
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
        // 兜底：即使隐藏时没处理到，打开时也按偏好设置重置一次。
        applyResetPreferences()
        reload()
        scrollToTop()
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

        configureContentFilterPopup()

        let titleBar = NSView()
        titleBar.translatesAutoresizingMaskIntoConstraints = false

        filterControl.translatesAutoresizingMaskIntoConstraints = false
        titleBar.addSubview(filterControl)

        settingsButton.bezelStyle = .inline
        settingsButton.isBordered = false
        settingsButton.imagePosition = .imageOnly
        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "设置")
        settingsButton.toolTip = "设置"
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.setContentHuggingPriority(.required, for: .horizontal)
        settingsButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleBar.addSubview(settingsButton)

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .tertiaryLabelColor
        statusLabel.alignment = .right
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        titleBar.addSubview(statusLabel)
        root.addArrangedSubview(titleBar)
        configureGroupBar()
        root.addArrangedSubview(groupBar)
        groupBar.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.documentView = tableView
        tableView.headerView = nil
        tableView.rowSizeStyle = .small
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.registerForDraggedTypes([Self.favoriteDragType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.doubleAction = #selector(pasteClickedItemAction)
        tableView.target = self
        tableView.onReturn = { [weak self] in self?.pasteSelectedItem() }
        tableView.onTab = { [weak self] in self?.toggleFilterMode() }
        tableView.groupMenuItems = { [weak self] in self?.moveToGroupMenuItem() }
        tableView.onCopy = { [weak self] in self?.copySelectedItem(shouldClose: false) }
        tableView.onDelete = { [weak self] in self?.deleteSelectedItem() }
        tableView.onUndoDelete = { [weak self] in self?.undoDeleteSelectedItem() }
        tableView.onEscape = { [weak self] in self?.window?.orderOut(nil) }
        tableView.onOpenLink = { [weak self] in self?.openSelectedItemLink() }
        tableView.onCopyLink = { [weak self] in self?.copySelectedItemLink() }
        tableView.hasLinkActions = { [weak self] in self?.selectedItemLinks.isEmpty == false }
        tableView.canTranslate = { [weak self] in self?.selectedItem?.contentType == .plainText }
        tableView.onTranslate = { [weak self] in
            guard let item = self?.selectedItem else { return }
            self?.translate(item)
        }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        root.addArrangedSubview(scrollView)

        searchField.placeholderString = "搜索文本、链接、文件或来源 App"
        searchField.controlSize = .small
        searchField.font = .systemFont(ofSize: 12)
        searchField.delegate = self
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let searchContainer = NSStackView()
        searchContainer.orientation = .horizontal
        searchContainer.spacing = 8
        searchContainer.alignment = .centerY
        searchContainer.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 8, right: 10)
        searchContainer.addArrangedSubview(searchField)
        searchContainer.addArrangedSubview(contentFilterPopup)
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
            settingsButton.trailingAnchor.constraint(equalTo: titleBar.trailingAnchor, constant: -10),
            settingsButton.centerYAnchor.constraint(equalTo: titleBar.centerYAnchor, constant: 2),
            settingsButton.widthAnchor.constraint(equalToConstant: 24),
            settingsButton.heightAnchor.constraint(equalToConstant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -8),
            statusLabel.centerYAnchor.constraint(equalTo: titleBar.centerYAnchor, constant: 2),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: filterControl.trailingAnchor, constant: 8),
            statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 120),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 210),
            contentFilterPopup.widthAnchor.constraint(equalToConstant: 112)
        ])
    }

    private func configureContentFilterPopup() {
        contentFilterPopup.removeAllItems()
        contentFilterPopup.controlSize = .small
        contentFilterPopup.font = .systemFont(ofSize: 12)
        contentFilterPopup.target = self
        contentFilterPopup.action = #selector(contentFilterChanged)
        contentFilterPopup.setContentHuggingPriority(.required, for: .horizontal)
        contentFilterPopup.setContentCompressionResistancePriority(.required, for: .horizontal)

        for mode in ContentFilterMode.allCases {
            let item = NSMenuItem(title: mode.title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: mode.symbolName, accessibilityDescription: mode.title)
            item.tag = mode.rawValue
            item.representedObject = mode.rawValue
            contentFilterPopup.menu?.addItem(item)
        }
        contentFilterPopup.selectItem(withTag: contentFilterMode.rawValue)
        if contentFilterPopup.selectedItem == nil {
            contentFilterPopup.selectItem(at: 0)
        }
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

    /// 浮动面板失去键盘焦点（用户点回其它 App）时自动隐藏，避免一直盖在其它窗口上。
    /// 面板失去焦点时隐藏，并按“偏好设置”重置搜索、标签和分组。
    /// 粘贴、Esc、点到其它 App、打开设置等所有隐藏方式都会走到这里。
    func windowDidResignKey(_ notification: Notification) {
        window?.orderOut(nil)
        if applyResetPreferences() {
            reload()
            scrollToTop()
        }
    }

    /// 按偏好设置重置窗口状态；有任何改变时返回 true。
    @discardableResult
    private func applyResetPreferences() -> Bool {
        var changed = false
        if settings.clearsSearchOnHide, !searchField.stringValue.isEmpty {
            searchField.stringValue = ""
            changed = true
        }
        if settings.resetsFavoriteGroupOnHide, favoriteGroupFilter != .all {
            favoriteGroupFilter = .all
            changed = true
        }
        if settings.resetsFilterModeOnHide, filterMode != .all {
            filterMode = .all
            filterControl.selectedSegment = FilterMode.all.rawValue
            changed = true
        }
        if changed {
            refreshGroupBar()
        }
        return changed
    }

    private func updateCompactChrome() {
        guard let width = window?.contentView?.bounds.width else { return }
        statusLabel.isHidden = width < 450
    }

    private func saveWindowFrame() {
        guard let window else { return }
        WindowFrameStore.save(window, named: Self.frameStoreName)
    }

    /// 搜索框获得焦点时也能用键盘操作列表：↑↓ 移动选中，Return 复制并关闭，Esc 先清空搜索再关闭。
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1)
        case #selector(NSResponder.moveToBeginningOfDocument(_:)), #selector(NSResponder.scrollToBeginningOfDocument(_:)):
            selectRow(0)
        case #selector(NSResponder.moveToEndOfDocument(_:)), #selector(NSResponder.scrollToEndOfDocument(_:)):
            selectRow(items.count - 1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)):
            moveSelection(by: -visibleRowCount)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)):
            moveSelection(by: visibleRowCount)
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            toggleFilterMode()
        case #selector(NSResponder.insertNewline(_:)):
            pasteSelectedItem()
        case #selector(NSResponder.cancelOperation(_:)):
            guard searchField.stringValue.isEmpty else { return false }
            window?.orderOut(nil)
        default:
            return false
        }
        return true
    }

    private var visibleRowCount: Int {
        max(1, tableView.rows(in: tableView.visibleRect).length - 1)
    }

    private func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let current = tableView.selectedRow < 0 ? (delta > 0 ? -1 : items.count) : tableView.selectedRow
        selectRow(current + delta)
    }

    private func selectRow(_ row: Int) {
        guard !items.isEmpty else { return }
        let clamped = min(max(row, 0), items.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: clamped), byExtendingSelection: false)
        tableView.scrollRowToVisible(clamped)
    }

    /// 搜索词变化后选中第一条并滚动到顶部。
    func controlTextDidChange(_ obj: Notification) {
        reload()
        scrollToTop()
    }

    private func scrollToTop() {
        guard !items.isEmpty else { return }
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(0)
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
        70
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let identifier = NSUserInterfaceItemIdentifier("HistoryCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? HistoryCellView(identifier: identifier)
        guard let historyCell = cell as? HistoryCellView else { return cell }
        historyCell.configure(
            with: item,
            onFavorite: { [weak self] in
                self?.toggleFavoriteState(itemID: item.id, currentValue: item.isFavorite)
            },
            onPin: { [weak self] in
                self?.togglePinnedState(itemID: item.id, currentValue: item.isPinned)
            },
            onOpenLink: { [weak self] in
                self?.openLinks(in: item)
            },
            onCopyLink: { [weak self] in
                self?.copyLinks(in: item)
            },
            onTranslate: { [weak self] in
                self?.translate(item)
            }
        )
        return historyCell
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        // 收藏模式下都可以拖：拖到分组栏移入分组，拖到列表内调整顺序。
        guard filterMode == .favorites, items.indices.contains(row) else { return nil }
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(items[row].id, forType: Self.favoriteDragType)
        return pasteboardItem
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard canReorderFavorites,
              let id = info.draggingPasteboard.string(forType: Self.favoriteDragType),
              let sourceIndex = items.firstIndex(where: { $0.id == id })
        else {
            return []
        }

        let pinnedCount = items.prefix { $0.isPinned }.count
        let allowedRows = items[sourceIndex].isPinned ? 0...pinnedCount : pinnedCount...items.count
        guard allowedRows.contains(row) else { return [] }
        tableView.setDropRow(row, dropOperation: .above)
        return .move
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard let id = info.draggingPasteboard.string(forType: Self.favoriteDragType),
              let sourceIndex = items.firstIndex(where: { $0.id == id })
        else {
            return false
        }

        var reordered = items
        let movedItem = reordered.remove(at: sourceIndex)
        let destination = min(row > sourceIndex ? row - 1 : row, reordered.count)
        reordered.insert(movedItem, at: destination)
        do {
            try store.reorderFavorites(ids: reordered.map(\.id))
            reload()
            selectItem(id: id)
            return true
        } catch {
            statusLabel.stringValue = "收藏排序失败"
            return false
        }
    }

    private var canReorderFavorites: Bool {
        filterMode == .favorites
            && searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && contentFilterMode == .all
    }

    private func reload() {
        do {
            let queriedItems = try store.query(
                searchText: searchField.stringValue,
                favoritesOnly: filterMode == .favorites,
                favoriteGroup: favoriteGroupFilter,
                limit: filterMode == .favorites ? 5_000 : settings.maxHistoryItems
            )
            items = queriedItems.filter(itemMatchesContentFilter)
            tableView.reloadData()
            if !items.isEmpty, tableView.selectedRow < 0 {
                tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            }
            let pauseText = settings.isRecordingPaused ? "，记录已暂停" : ""
            let filterText = filterMode == .favorites ? "收藏\(currentGroupSuffix)" : "全部"
            statusLabel.stringValue = "\(filterText) · \(contentFilterName)：\(items.count) 条记录\(pauseText)"
        } catch {
            statusLabel.stringValue = "读取历史失败"
        }
    }

    @objc private func filterChanged() {
        filterMode = FilterMode(rawValue: filterControl.selectedSegment) ?? .all
        refreshGroupBar()
        reload()
        scrollToTop()
    }


    /// Tab / Shift+Tab：在“全部”和“收藏”之间切换。
    private func toggleFilterMode() {
        guard !groupBar.isEditingName else { return }
        filterControl.selectedSegment = filterMode == .all ? FilterMode.favorites.rawValue : FilterMode.all.rawValue
        filterChanged()
    }

    // MARK: - Favorite groups

    private func configureGroupBar() {
        groupBar.onSelect = { [weak self] filter in
            self?.favoriteGroupFilter = filter
            self?.refreshGroupBar()
            self?.reload()
            self?.scrollToTop()
        }
        groupBar.onCreate = { [weak self] name in self?.createGroup(named: name) }
        groupBar.onRename = { [weak self] id, name in
            do {
                try self?.store.renameFavoriteGroup(id: id, name: name)
            } catch {
                self?.statusLabel.stringValue = error.localizedDescription
            }
            self?.refreshGroupBar()
            self?.reload()
        }
        groupBar.onDelete = { [weak self] group in self?.deleteGroup(group) }
        groupBar.onDropItem = { [weak self] itemID, groupID in self?.move(itemID: itemID, toGroup: groupID) }
        refreshGroupBar()
    }

    private func refreshGroupBar() {
        favoriteGroups = (try? store.favoriteGroups()) ?? []
        if case .group(let id) = favoriteGroupFilter, !favoriteGroups.contains(where: { $0.id == id }) {
            favoriteGroupFilter = .all
        }
        groupBar.isHidden = filterMode != .favorites
        groupBar.update(groups: favoriteGroups, selection: favoriteGroupFilter)
    }

    private var currentGroupSuffix: String {
        switch favoriteGroupFilter {
        case .all: return ""
        case .ungrouped: return " · 未分组"
        case .group(let id): return favoriteGroups.first { $0.id == id }.map { " · \($0.name)" } ?? ""
        }
    }

    private func createGroup(named name: String, moving itemID: String? = nil) {
        do {
            let group = try store.createFavoriteGroup(name: name)
            if let itemID {
                try store.moveToFavoriteGroup(id: itemID, groupID: group.id)
            }
            favoriteGroupFilter = .group(group.id)
            refreshGroupBar()
            reload()
            statusLabel.stringValue = "已新建分组“\(group.name)”"
        } catch {
            statusLabel.stringValue = error.localizedDescription
        }
    }

    private func deleteGroup(_ group: FavoriteGroup) {
        do {
            try store.deleteFavoriteGroup(id: group.id)
            refreshGroupBar()
            reload()
            statusLabel.stringValue = "已删除分组“\(group.name)”，其中的收藏移到了未分组"
        } catch {
            statusLabel.stringValue = error.localizedDescription
        }
    }

    private func move(itemID: String, toGroup groupID: String?) {
        do {
            try store.moveToFavoriteGroup(id: itemID, groupID: groupID)
            let name = groupID.flatMap { id in favoriteGroups.first { $0.id == id }?.name } ?? "未分组"
            reload()
            statusLabel.stringValue = "已移到“\(name)”"
        } catch {
            statusLabel.stringValue = error.localizedDescription
        }
    }

    /// 右键菜单：移到分组（未收藏的条目会同时被收藏）。
    private func moveToGroupMenuItem() -> NSMenuItem? {
        guard let item = selectedItem else { return nil }
        let submenu = NSMenu()
        let ungrouped = NSMenuItem(title: "未分组", action: #selector(moveSelectedFromMenu(_:)), keyEquivalent: "")
        ungrouped.target = self
        ungrouped.state = item.isFavorite && item.favoriteGroupID == nil ? .on : .off
        submenu.addItem(ungrouped)
        for group in favoriteGroups {
            let entry = NSMenuItem(title: group.name, action: #selector(moveSelectedFromMenu(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = group.id
            entry.state = item.favoriteGroupID == group.id ? .on : .off
            submenu.addItem(entry)
        }
        submenu.addItem(.separator())
        let create = NSMenuItem(title: "新建分组并移入…", action: #selector(createGroupForSelectedItem), keyEquivalent: "")
        create.target = self
        submenu.addItem(create)

        let menuItem = NSMenuItem(title: item.isFavorite ? "移到分组" : "收藏到分组", action: nil, keyEquivalent: "")
        menuItem.submenu = submenu
        return menuItem
    }

    @objc private func moveSelectedFromMenu(_ sender: NSMenuItem) {
        guard let item = selectedItem else { return }
        move(itemID: item.id, toGroup: sender.representedObject as? String)
    }

    /// 切到收藏模式，在分组栏里输入名称；按 Return 后新建分组并把条目移进去。
    @objc private func createGroupForSelectedItem() {
        guard let item = selectedItem else { return }
        let itemID = item.id
        if filterMode != .favorites {
            filterControl.selectedSegment = FilterMode.favorites.rawValue
            filterChanged()
        }
        groupBar.beginCreating { [weak self] name in
            self?.createGroup(named: name, moving: itemID)
        }
    }


    @objc private func contentFilterChanged() {
        contentFilterMode = ContentFilterMode(rawValue: contentFilterPopup.selectedItem?.tag ?? ContentFilterMode.all.rawValue) ?? .all
        reload()
        scrollToTop()
    }

    @objc private func openSettings() {
        onSettings()
    }

    /// 双击：写入剪贴板 → 隐藏面板 → 向原前台 App 发送 Command+V。
    /// 未授予辅助功能权限时回退为仅复制，并保留面板显示提示。
    @objc private func pasteClickedItemAction() {
        guard tableView.clickedRow >= 0, tableView.clickedRow == tableView.selectedRow else { return }
        pasteSelectedItem()
    }

    /// 双击或按 Return：写入剪贴板后隐藏窗口，粘贴到唤起前的输入位置。
    private func pasteSelectedItem() {
        guard copySelectedItem(shouldClose: false) else { return }

        guard PasteSimulator.isTrusted(prompt: true) else {
            statusLabel.stringValue = "已复制，开启辅助功能权限后可直接粘贴"
            return
        }
        window?.orderOut(nil)
        PasteSimulator.pasteToFrontmostApp()
    }

    @discardableResult
    private func copySelectedItem(shouldClose: Bool) -> Bool {
        guard let item = selectedItem else { return false }
        NotificationCenter.default.post(name: .cvAssistantSuppressClipboardHash, object: item.contentHash)
        guard writeItemToPasteboard(item) else {
            statusLabel.stringValue = "复制失败，原内容可能不可用"
            return false
        }
        try? store.incrementUseCount(id: item.id)
        statusLabel.stringValue = "已复制选中内容"
        if shouldClose {
            window?.orderOut(nil)
        }
        return true
    }

    private func writeItemToPasteboard(_ item: ClipboardItem) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        switch item.contentType {
        case .plainText, .url:
            return pasteboard.setString(item.fullText, forType: .string)
        case .file:
            guard let metadata = ClipboardMetadataCodec.decode(ClipboardFileMetadata.self, from: item.metadataJSON),
                  !metadata.paths.isEmpty,
                  metadata.paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) })
            else {
                return false
            }
            let urls = metadata.paths.map { URL(fileURLWithPath: $0) as NSURL }
            return pasteboard.writeObjects(urls)
        case .image:
            guard let metadata = ClipboardMetadataCodec.decode(ClipboardImageMetadata.self, from: item.metadataJSON),
                  let pngData = try? Data(contentsOf: URL(fileURLWithPath: metadata.imagePath))
            else {
                return false
            }
            pasteboard.declareTypes([.png, .tiff], owner: nil)
            let wrotePNG = pasteboard.setData(pngData, forType: .png)
            if let image = NSImage(data: pngData), let tiffData = image.tiffRepresentation {
                pasteboard.setData(tiffData, forType: .tiff)
            }
            return wrotePNG
        }
    }

    private func translate(_ item: ClipboardItem) {
        guard item.contentType == .plainText else { return }
        window?.orderOut(nil)
        onTranslate?(item.fullText)
    }

    private var selectedItemLinks: [URL] {
        guard let selectedItem else { return [] }
        return links(in: selectedItem)
    }

    private func openSelectedItemLink() {
        guard let selectedItem else { return }
        openLinks(in: selectedItem)
    }

    private func copySelectedItemLink() {
        guard let selectedItem else { return }
        copyLinks(in: selectedItem)
    }

    private func openLinks(in item: ClipboardItem) {
        guard let url = links(in: item).first else {
            statusLabel.stringValue = "选中内容没有可打开的链接"
            return
        }
        NSWorkspace.shared.open(url)
        statusLabel.stringValue = "已打开链接"
    }

    private func copyLinks(in item: ClipboardItem) {
        let links = links(in: item)
        guard !links.isEmpty else {
            statusLabel.stringValue = "选中内容没有可复制的链接"
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.map(\.absoluteString).joined(separator: "\n"), forType: .string)
        statusLabel.stringValue = links.count == 1 ? "已复制链接" : "已复制 \(links.count) 个链接"
    }

    private func links(in item: ClipboardItem) -> [URL] {
        switch item.contentType {
        case .plainText, .url:
            return ClipboardLinkExtractor.links(in: item.fullText)
        case .image, .file:
            return []
        }
    }

    private func itemMatchesContentFilter(_ item: ClipboardItem) -> Bool {
        switch contentFilterMode {
        case .all:
            return true
        case .text:
            return item.contentType == .plainText && links(in: item).isEmpty
        case .link:
            return item.contentType == .url || !links(in: item).isEmpty
        case .image:
            return item.contentType == .image
        case .file:
            return item.contentType == .file
        }
    }

    private var contentFilterName: String {
        contentFilterMode.title
    }

    @objc private func deleteSelectedItem() {
        guard let item = selectedItem else { return }
        let selectedRow = tableView.selectedRow
        do {
            if let lastDeletedItem {
                store.purgeResources(for: lastDeletedItem)
            }
            try store.deleteItem(id: item.id, preserveResources: true)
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

    private func togglePinnedState(itemID: String, currentValue: Bool) {
        do {
            try store.setPinned(id: itemID, isPinned: !currentValue)
            reload()
            selectItem(id: itemID)
        } catch {
            statusLabel.stringValue = "置顶状态更新失败"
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
            if let lastDeletedItem {
                store.purgeResources(for: lastDeletedItem)
            }
            lastDeletedItem = nil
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
    private let copyLinkButton = NSButton()
    private let openLinkButton = NSButton()
    private let pinButton = NSButton()
    private let favoriteButton = NSButton()
    private let translateButton = NSButton()
    private let visualContainer = NSView()
    private let thumbnailImageView = NSImageView()
    private let textStack = NSStackView()
    private let rightContainer = NSView()
    private let actionStack = NSStackView()
    private let actionButtonRow = NSStackView()
    private var visualWidthConstraint: NSLayoutConstraint?
    private var textVisualGapConstraint: NSLayoutConstraint?
    private var trackingAreaRef: NSTrackingArea?
    private var onFavorite: (() -> Void)?
    private var onPin: (() -> Void)?
    private var onOpenLink: (() -> Void)?
    private var onCopyLink: (() -> Void)?
    private var onTranslate: (() -> Void)?
    private var hasLinks = false
    private var isText = false

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        buildUI()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func buildUI() {
        visualContainer.translatesAutoresizingMaskIntoConstraints = false
        visualContainer.wantsLayer = true
        visualContainer.layer?.cornerRadius = 5
        visualContainer.layer?.masksToBounds = true
        visualContainer.isHidden = true
        addSubview(visualContainer)

        thumbnailImageView.imageScaling = .scaleProportionallyUpOrDown
        thumbnailImageView.translatesAutoresizingMaskIntoConstraints = false
        visualContainer.addSubview(thumbnailImageView)

        textStack.orientation = .vertical
        textStack.spacing = 2
        textStack.alignment = .leading
        textStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textStack)

        titleLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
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

        configureActionButton(translateButton, symbolName: "character.bubble", accessibilityDescription: "翻译", tooltip: "翻译", action: #selector(translateClicked))
        configureActionButton(copyLinkButton, symbolName: "link", accessibilityDescription: "提取 URL", tooltip: "提取 URL", action: #selector(copyLinkClicked))
        configureActionButton(openLinkButton, symbolName: "arrow.up.right.square", accessibilityDescription: "打开 URL", tooltip: "打开 URL", action: #selector(openLinkClicked))
        configureActionButton(pinButton, symbolName: "pin", accessibilityDescription: "置顶", tooltip: "置顶", action: #selector(pinClicked))
        configureActionButton(favoriteButton, symbolName: "star", accessibilityDescription: "收藏", tooltip: "收藏", action: #selector(favoriteClicked))

        rightContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rightContainer)

        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(metaLabel)
        actionStack.orientation = .vertical
        actionStack.spacing = 2
        actionStack.alignment = .trailing
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        actionStack.addArrangedSubview(timeLabel)

        actionButtonRow.orientation = .horizontal
        actionButtonRow.spacing = 3
        actionButtonRow.alignment = .centerY
        actionButtonRow.translatesAutoresizingMaskIntoConstraints = false
        actionButtonRow.addArrangedSubview(translateButton)
        actionButtonRow.addArrangedSubview(copyLinkButton)
        actionButtonRow.addArrangedSubview(openLinkButton)
        actionButtonRow.addArrangedSubview(pinButton)
        actionButtonRow.addArrangedSubview(favoriteButton)
        actionStack.addArrangedSubview(actionButtonRow)
        rightContainer.addSubview(actionStack)

        let visualWidth = visualContainer.widthAnchor.constraint(equalToConstant: 0)
        visualWidthConstraint = visualWidth
        let textGap = textStack.leadingAnchor.constraint(equalTo: visualContainer.trailingAnchor)
        textVisualGapConstraint = textGap

        NSLayoutConstraint.activate([
            visualContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            visualContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            visualContainer.heightAnchor.constraint(equalToConstant: 42),
            visualWidth,
            thumbnailImageView.leadingAnchor.constraint(equalTo: visualContainer.leadingAnchor),
            thumbnailImageView.trailingAnchor.constraint(equalTo: visualContainer.trailingAnchor),
            thumbnailImageView.topAnchor.constraint(equalTo: visualContainer.topAnchor),
            thumbnailImageView.bottomAnchor.constraint(equalTo: visualContainer.bottomAnchor),
            textGap,
            textStack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 4),
            textStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: rightContainer.leadingAnchor, constant: -8),
            textStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            titleLabel.heightAnchor.constraint(lessThanOrEqualToConstant: 46),
            rightContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            rightContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            rightContainer.widthAnchor.constraint(equalToConstant: 112),
            rightContainer.heightAnchor.constraint(equalToConstant: 42),
            actionStack.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            actionStack.topAnchor.constraint(equalTo: rightContainer.topAnchor),
            actionStack.bottomAnchor.constraint(lessThanOrEqualTo: rightContainer.bottomAnchor),
            timeLabel.widthAnchor.constraint(equalTo: rightContainer.widthAnchor),
            translateButton.widthAnchor.constraint(equalToConstant: 18),
            translateButton.heightAnchor.constraint(equalToConstant: 18),
            copyLinkButton.widthAnchor.constraint(equalToConstant: 18),
            copyLinkButton.heightAnchor.constraint(equalToConstant: 18),
            openLinkButton.widthAnchor.constraint(equalToConstant: 18),
            openLinkButton.heightAnchor.constraint(equalToConstant: 18),
            pinButton.widthAnchor.constraint(equalToConstant: 18),
            pinButton.heightAnchor.constraint(equalToConstant: 18),
            favoriteButton.widthAnchor.constraint(equalToConstant: 18),
            favoriteButton.heightAnchor.constraint(equalToConstant: 18)
        ])
    }

    private func configureActionButton(
        _ button: NSButton,
        symbolName: String,
        accessibilityDescription: String,
        tooltip: String,
        action: Selector
    ) {
        button.bezelStyle = .inline
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)
        button.toolTip = tooltip
        button.target = self
        button.action = action
        button.alphaValue = 0
        button.isHidden = true
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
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
        showActionButtons(true)
    }

    override func mouseExited(with event: NSEvent) {
        showActionButtons(false)
    }

    func configure(
        with item: ClipboardItem,
        onFavorite: @escaping () -> Void,
        onPin: @escaping () -> Void,
        onOpenLink: @escaping () -> Void,
        onCopyLink: @escaping () -> Void,
        onTranslate: @escaping () -> Void
    ) {
        self.onFavorite = onFavorite
        self.onPin = onPin
        self.onOpenLink = onOpenLink
        self.onCopyLink = onCopyLink
        self.onTranslate = onTranslate
        hasLinks = Self.hasLinks(in: item)
        isText = item.contentType == .plainText
        configureVisual(for: item)

        let typeText = Self.typeText(for: item.contentType)
        titleLabel.stringValue = Self.titleText(for: item)
        titleLabel.preferredMaxLayoutWidth = max(120, bounds.width - 172)
        let source = item.sourceAppName ?? "未知来源"
        let favorite = item.isPinned ? " · 已置顶" : (item.isFavorite ? " · 已收藏" : "")
        metaLabel.stringValue = Self.metaText(for: item, source: source, favorite: favorite)
        timeLabel.stringValue = Self.relativeDate(item.createdAt)
        favoriteButton.state = item.isFavorite ? .on : .off
        favoriteButton.image = NSImage(
            systemSymbolName: item.isFavorite ? "star.fill" : "star",
            accessibilityDescription: item.isFavorite ? "取消收藏" : "收藏"
        )
        favoriteButton.toolTip = item.isFavorite ? "取消收藏" : "收藏"
        pinButton.state = item.isPinned ? .on : .off
        pinButton.image = NSImage(
            systemSymbolName: item.isPinned ? "pin.fill" : "pin",
            accessibilityDescription: item.isPinned ? "取消置顶" : "置顶"
        )
        pinButton.toolTip = item.isPinned ? "取消置顶" : "置顶"
        showActionButtons(false)
        setAccessibilityLabel("\(typeText)，\(item.previewText)，来源 \(source)，\(Self.relativeDate(item.createdAt))")
    }

    private func configureVisual(for item: ClipboardItem) {
        thumbnailImageView.image = nil
        visualContainer.layer?.backgroundColor = NSColor.clear.cgColor

        switch item.contentType {
        case .plainText, .url:
            visualContainer.isHidden = true
            visualWidthConstraint?.constant = 0
            textVisualGapConstraint?.constant = 0
        case .image:
            visualContainer.isHidden = false
            visualWidthConstraint?.constant = 42
            textVisualGapConstraint?.constant = 8
            if let thumbnailPath = item.thumbnailPath,
               let thumbnail = NSImage(contentsOfFile: thumbnailPath) {
                thumbnailImageView.image = thumbnail
            } else {
                thumbnailImageView.image = NSImage(systemSymbolName: "photo", accessibilityDescription: "图片")
            }
            visualContainer.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.12).cgColor
        case .file:
            visualContainer.isHidden = false
            visualWidthConstraint?.constant = 34
            textVisualGapConstraint?.constant = 8
            if let metadata = ClipboardMetadataCodec.decode(ClipboardFileMetadata.self, from: item.metadataJSON),
               let path = metadata.paths.first {
                let icon = NSWorkspace.shared.icon(forFile: path)
                icon.size = NSSize(width: 28, height: 28)
                thumbnailImageView.image = icon
            } else {
                thumbnailImageView.image = NSImage(systemSymbolName: "doc", accessibilityDescription: "文件")
            }
        }
    }

    @objc private func favoriteClicked() {
        onFavorite?()
    }

    @objc private func pinClicked() {
        onPin?()
    }

    @objc private func openLinkClicked() {
        onOpenLink?()
    }

    @objc private func copyLinkClicked() {
        onCopyLink?()
    }

    @objc private func translateClicked() {
        onTranslate?()
    }

    private func showActionButtons(_ show: Bool) {
        actionButtonRow.isHidden = !show
        let showLinkButtons = show && hasLinks
        translateButton.isHidden = !(show && isText)
        translateButton.alphaValue = show && isText ? 1 : 0
        copyLinkButton.isHidden = !showLinkButtons
        openLinkButton.isHidden = !showLinkButtons
        pinButton.isHidden = !show
        favoriteButton.isHidden = !show
        copyLinkButton.alphaValue = showLinkButtons ? 1 : 0
        openLinkButton.alphaValue = showLinkButtons ? 1 : 0
        pinButton.alphaValue = show ? 1 : 0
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

    private static func titleText(for item: ClipboardItem) -> String {
        switch item.contentType {
        case .plainText, .url, .image:
            return displayPreview(from: item.previewText)
        case .file:
            guard let metadata = ClipboardMetadataCodec.decode(ClipboardFileMetadata.self, from: item.metadataJSON),
                  let firstPath = metadata.paths.first
            else {
                return "文件"
            }
            let firstName = URL(fileURLWithPath: firstPath).lastPathComponent
            return metadata.paths.count == 1 ? firstName : "\(firstName) 等 \(metadata.paths.count) 个文件"
        }
    }

    private static func metaText(
        for item: ClipboardItem,
        source: String,
        favorite: String
    ) -> String {
        switch item.contentType {
        case .file:
            if let metadata = ClipboardMetadataCodec.decode(ClipboardFileMetadata.self, from: item.metadataJSON),
               let path = metadata.paths.first {
                return "\(path)\(favorite)"
            }
            return "\(source)\(favorite)"
        case .image:
            if let metadata = ClipboardMetadataCodec.decode(ClipboardImageMetadata.self, from: item.metadataJSON) {
                return "\(metadata.width) × \(metadata.height) · \(formatBytes(metadata.byteCount))\(favorite)"
            }
            return "\(source)\(favorite)"
        case .plainText, .url:
            return "\(source)\(favorite)"
        }
    }

    private static func hasLinks(in item: ClipboardItem) -> Bool {
        switch item.contentType {
        case .plainText, .url:
            return !ClipboardLinkExtractor.links(in: item.fullText).isEmpty
        case .image, .file:
            return false
        }
    }

    private static func typeText(for contentType: ClipboardContentType) -> String {
        switch contentType {
        case .plainText:
            return "文本"
        case .url:
            return "链接"
        case .image:
            return "图片"
        case .file:
            return "文件"
        }
    }

    private static func formatBytes(_ byteCount: Int) -> String {
        if byteCount < 1024 {
            return "\(byteCount) B"
        }
        let kilobytes = Double(byteCount) / 1024
        if kilobytes < 1024 {
            return String(format: "%.0f KB", kilobytes)
        }
        return String(format: "%.1f MB", kilobytes / 1024)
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
    var onOpenLink: (() -> Void)?
    var onCopyLink: (() -> Void)?
    var hasLinkActions: (() -> Bool)?
    var canTranslate: (() -> Bool)?
    var onTranslate: (() -> Void)?
    var onTab: (() -> Void)?
    /// 右键菜单中的“移到分组”子菜单。
    var groupMenuItems: (() -> NSMenuItem?)?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c":
                onCopy?()
                return
            case "o":
                onOpenLink?()
                return
            case "z":
                onUndoDelete?()
                return
            default:
                break
            }
        }

        switch event.keyCode {
        case 48:
            onTab?()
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
        if canTranslate?() == true {
            let translateItem = NSMenuItem(title: "翻译", action: #selector(translateFromContextMenu), keyEquivalent: "")
            translateItem.target = self
            menu.addItem(translateItem)
            menu.addItem(.separator())
        }
        if hasLinkActions?() == true {
            let openLinkItem = NSMenuItem(title: "打开链接", action: #selector(openLinkFromContextMenu), keyEquivalent: "")
            openLinkItem.target = self
            menu.addItem(openLinkItem)

            let copyLinkItem = NSMenuItem(title: "复制链接", action: #selector(copyLinkFromContextMenu), keyEquivalent: "")
            copyLinkItem.target = self
            menu.addItem(copyLinkItem)
            menu.addItem(.separator())
        }
        if let groupItem = groupMenuItems?() {
            menu.addItem(groupItem)
            menu.addItem(.separator())
        }
        let deleteItem = NSMenuItem(title: "删除", action: #selector(deleteFromContextMenu), keyEquivalent: "")
        deleteItem.target = self
        menu.addItem(deleteItem)
        return menu
    }

    @objc private func translateFromContextMenu() {
        onTranslate?()
    }

    @objc private func deleteFromContextMenu() {
        onDelete?()
    }

    @objc private func openLinkFromContextMenu() {
        onOpenLink?()
    }

    @objc private func copyLinkFromContextMenu() {
        onCopyLink?()
    }
}
