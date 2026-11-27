import AppKit
import CVAssistantCore

/// 收藏模式下的分组栏：全部 / 未分组 / 各分组 / 新建。
/// 点击切换分组；把收藏拖到分组上即可移入；双击或右键可以重命名、删除。
/// 名称直接在栏内编辑（不弹窗），因为历史面板不激活 App，弹窗拿不到键盘输入。
final class FavoriteGroupBar: NSView, NSTextFieldDelegate {
    static let height: CGFloat = 32

    var onSelect: ((FavoriteGroupFilter) -> Void)?
    var onCreate: ((String) -> Void)?
    var onRename: ((String, String) -> Void)?
    var onDelete: ((FavoriteGroup) -> Void)?
    /// 拖放：条目 ID、目标分组 ID（nil 为未分组）。
    var onDropItem: ((String, String?) -> Void)?

    private let dragType: NSPasteboard.PasteboardType
    private let scrollView = NSScrollView()
    private let stack = NSStackView()
    private var groups: [FavoriteGroup] = []
    private var selection: FavoriteGroupFilter = .all
    private let editor = NSTextField()
    /// 正在编辑：nil 表示新建，否则为被重命名的分组 ID。
    private var editingGroupID: String??
    /// 本次新建完成后执行一次（例如把右键的条目移进新分组）；取消时丢弃。
    private var pendingCreateHandler: ((String) -> Void)?

    init(dragType: NSPasteboard.PasteboardType) {
        self.dragType = dragType
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        editor.font = .systemFont(ofSize: 12)
        editor.placeholderString = "分组名称"
        editor.bezelStyle = .roundedBezel
        editor.controlSize = .small
        editor.delegate = self
        editor.translatesAutoresizingMaskIntoConstraints = false
        editor.widthAnchor.constraint(equalToConstant: 110).isActive = true

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            document.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            document.bottomAnchor.constraint(equalTo: scrollView.contentView.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            document.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    var isEditingName: Bool { editingGroupID != nil }

    func update(groups: [FavoriteGroup], selection: FavoriteGroupFilter) {
        self.groups = groups
        self.selection = selection
        rebuild()
    }

    /// 在栏内出现输入框，输入名称后按 Return 新建。
    func beginCreating(then handler: ((String) -> Void)? = nil) {
        pendingCreateHandler = handler
        beginEditing(groupID: .some(nil), initialName: "")
    }

    func beginRenaming(_ group: FavoriteGroup) {
        beginEditing(groupID: .some(group.id), initialName: group.name)
    }

    // MARK: - Build

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        addChip(title: "全部", filter: .all, group: nil)
        addChip(title: "未分组", filter: .ungrouped, group: nil)
        for group in groups {
            if case .some(.some(let id)) = editingGroupID, id == group.id {
                stack.addArrangedSubview(editor)
            } else {
                addChip(title: group.name, filter: .group(group.id), group: group)
            }
        }
        if case .some(.none) = editingGroupID {
            stack.addArrangedSubview(editor)
        } else {
            let add = HoverIconButton(symbol: "plus", tooltip: "新建分组")
            add.target = self
            add.action = #selector(addClicked)
            stack.addArrangedSubview(add)
        }
    }

    private func addChip(title: String, filter: FavoriteGroupFilter, group: FavoriteGroup?) {
        let chip = GroupChipView(title: title, isSelected: filter == selection, dragType: dragType)
        chip.onClick = { [weak self] in self?.onSelect?(filter) }
        chip.onDoubleClick = { [weak self] in
            guard let group else { return }
            self?.beginRenaming(group)
        }
        // “全部”不接收拖放；“未分组”拖入表示移出分组。
        if filter != .all {
            let target: String? = group?.id
            chip.onDrop = { [weak self] itemID in self?.onDropItem?(itemID, target) }
        }
        if let group {
            chip.menuProvider = { [weak self] in self?.menu(for: group) }
            chip.toolTip = "拖动收藏到这里可以移入分组；双击重命名"
        } else if filter == .ungrouped {
            chip.toolTip = "拖动收藏到这里可以移出分组"
        }
        stack.addArrangedSubview(chip)
    }

    private func menu(for group: FavoriteGroup) -> NSMenu {
        let menu = NSMenu()
        let rename = NSMenuItem(title: "重命名", action: #selector(renameFromMenu(_:)), keyEquivalent: "")
        rename.representedObject = group.id
        rename.target = self
        menu.addItem(rename)
        let delete = NSMenuItem(title: "删除分组（保留收藏）", action: #selector(deleteFromMenu(_:)), keyEquivalent: "")
        delete.representedObject = group.id
        delete.target = self
        menu.addItem(delete)
        return menu
    }

    // MARK: - Editing

    private func beginEditing(groupID: String??, initialName: String) {
        editingGroupID = groupID
        rebuild()
        editor.stringValue = initialName
        window?.makeFirstResponder(editor)
        editor.currentEditor()?.selectAll(nil)
        scrollView.contentView.scrollToVisible(editor.frame)
    }

    private func finishEditing(commit: Bool) {
        guard let target = editingGroupID else { return }
        editingGroupID = nil
        let createHandler = pendingCreateHandler ?? onCreate
        pendingCreateHandler = nil
        let name = editor.stringValue
        if commit, FavoriteGroup.normalizedName(name) != nil {
            switch target {
            case .none: createHandler?(name)
            case .some(let id): onRename?(id, name)
            }
        }
        rebuild()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            finishEditing(commit: true)
        case #selector(NSResponder.cancelOperation(_:)):
            finishEditing(commit: false)
        default:
            return false
        }
        return true
    }

    /// 点到别处时按已输入的名称保存。
    func controlTextDidEndEditing(_ obj: Notification) {
        finishEditing(commit: true)
    }

    @objc private func addClicked() {
        beginCreating()
    }

    @objc private func renameFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let group = groups.first(where: { $0.id == id }) else { return }
        beginRenaming(group)
    }

    @objc private func deleteFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let group = groups.first(where: { $0.id == id }) else { return }
        onDelete?(group)
    }
}

/// 分组胶囊：选中时强调色底，悬停/拖入时浅色高亮。
private final class GroupChipView: NSView {
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onDrop: ((String) -> Void)?
    var menuProvider: (() -> NSMenu?)?

    private let label = NSTextField(labelWithString: "")
    private let isSelected: Bool
    private let dragType: NSPasteboard.PasteboardType
    private var isHovering = false
    private var isDropTarget = false
    private var trackingAreaRef: NSTrackingArea?

    init(title: String, isSelected: Bool, dragType: NSPasteboard.PasteboardType) {
        self.isSelected = isSelected
        self.dragType = dragType
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 11

        label.stringValue = title
        label.font = .systemFont(ofSize: 12, weight: isSelected ? .semibold : .regular)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 22),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 140),
        ])
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        registerForDraggedTypes([dragType])
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let background: NSColor
        if isDropTarget {
            background = NSColor.controlAccentColor.withAlphaComponent(0.35)
        } else if isSelected {
            background = .controlAccentColor
        } else {
            background = NSColor.labelColor.withAlphaComponent(isHovering ? 0.1 : 0.05)
        }
        layer?.backgroundColor = background.cgColor
        label.textColor = isSelected && !isDropTarget ? .white : .labelColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovering = false; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        if event.clickCount >= 2 {
            onDoubleClick?()
        } else {
            onClick?()
        }
    }

    override func mouseDown(with event: NSEvent) {}

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    // MARK: - Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard onDrop != nil, sender.draggingPasteboard.string(forType: dragType) != nil else { return [] }
        isDropTarget = true
        needsDisplay = true
        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTarget = false
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTarget = false
        needsDisplay = true
        guard let id = sender.draggingPasteboard.string(forType: dragType), let onDrop else { return false }
        onDrop(id)
        return true
    }
}
