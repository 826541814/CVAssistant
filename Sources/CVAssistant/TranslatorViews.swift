import AppKit

/// 翻译窗口用到的小组件：卡片背景、自适应高度文本框、图标按钮、语言标签。
@MainActor
enum TranslatorUI {
    static let cardCornerRadius: CGFloat = 10
    static let iconSize: CGFloat = 26
    static let symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)

    static func iconButton(symbol: String, tooltip: String, target: AnyObject?, action: Selector) -> HoverIconButton {
        let button = HoverIconButton(symbol: symbol, tooltip: tooltip)
        button.target = target
        button.action = action
        return button
    }

    static func horizontalStack(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        // 工具栏/按钮行高度固定，窗口拉伸时不吸收多余高度。
        stack.setContentHuggingPriority(.required, for: .vertical)
        return stack
    }

    static func flexibleSpacer() -> NSView {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return spacer
    }
}

/// 圆角浅色卡片，内部是一个纵向 stack。
final class TranslatorCardView: NSView {
    let stack = NSStackView()

    init(insets: NSEdgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 10, right: 14)) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = TranslatorUI.cardCornerRadius

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.distribution = .fill
        stack.edgeInsets = insets
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    /// 让子视图横向撑满卡片内容区。
    func addFullWidth(_ view: NSView) {
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(
            equalTo: stack.widthAnchor,
            constant: -(stack.edgeInsets.left + stack.edgeInsets.right)
        ).isActive = true
    }
}

/// 内容少时按文字高度显示，超过 `maxHeight` 后出现滚动条。
final class GrowingTextView: NSView {
    let textView: NSTextView
    private let scrollView: NSScrollView
    private let minHeight: CGFloat
    private let maxHeight: CGFloat
    private var heightConstraint: NSLayoutConstraint!

    /// `preferredPriority`：内容高度约束的优先级。低于窗口尺寸约束时，用户拖动窗口可以压缩/拉伸它。
    init(editable: Bool, fontSize: CGFloat, minHeight: CGFloat, maxHeight: CGFloat, preferredPriority: NSLayoutConstraint.Priority) {
        scrollView = NSTextView.scrollableTextView()
        // swiftlint:disable:next force_cast
        textView = scrollView.documentView as! NSTextView
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        textView.isEditable = editable
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = editable
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: fontSize)
        textView.textColor = .labelColor
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes[.paragraphStyle] = paragraph

        heightConstraint = heightAnchor.constraint(equalToConstant: minHeight)
        heightConstraint.priority = preferredPriority
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: minHeight),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightConstraint
        ])
    }

    required init?(coder: NSCoder) { nil }

    var string: String {
        get { textView.string }
        set {
            textView.string = newValue
            if let paragraph = textView.defaultParagraphStyle {
                textView.textStorage?.addAttribute(
                    .paragraphStyle, value: paragraph,
                    range: NSRange(location: 0, length: (newValue as NSString).length)
                )
            }
        }
    }

    var textColor: NSColor? {
        get { textView.textColor }
        set { textView.textColor = newValue }
    }

    /// 根据当前宽度重新计算高度。需在宽度确定（完成一次布局）后调用。
    func updateHeight() {
        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer,
              bounds.width > 0
        else { return }
        container.containerSize = NSSize(width: bounds.width, height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)
        let used = ceil(layoutManager.usedRect(for: container).height)
        heightConstraint.constant = min(max(used, minHeight), maxHeight)
    }
}

/// “识别为 英语”这种胶囊标签。
final class CapsuleLabel: NSView {
    private let prefixLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 11
        prefixLabel.font = .systemFont(ofSize: 12)
        prefixLabel.textColor = .tertiaryLabelColor
        valueLabel.font = .systemFont(ofSize: 12)
        valueLabel.textColor = .linkColor
        let stack = TranslatorUI.horizontalStack([prefixLabel, valueLabel], spacing: 4)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
    }

    func set(prefix: String, value: String) {
        prefixLabel.stringValue = prefix
        valueLabel.stringValue = value
    }
}

/// 图标按钮：悬停时出现圆角底色并加深图标，按下时底色更深，鼠标变成手形；
/// 支持“激活”状态（固定、朗读中）和操作成功后短暂显示对勾。
final class HoverIconButton: NSButton {
    private static let flashDuration: TimeInterval = 1.2

    private var isHovering = false
    private var isPressing = false
    private var trackingAreaRef: NSTrackingArea?
    private var baseSymbol: String
    private var baseTooltip: String
    private var flashWorkItem: DispatchWorkItem?
    private var isFlashing = false

    /// 激活状态显示强调色。
    var isActive = false {
        didSet { updateAppearance() }
    }

    init(symbol: String, tooltip: String) {
        baseSymbol = symbol
        baseTooltip = tooltip
        super.init(frame: .zero)
        bezelStyle = .inline
        isBordered = false
        imagePosition = .imageOnly
        wantsLayer = true
        layer?.cornerRadius = 6
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: TranslatorUI.iconSize),
            heightAnchor.constraint(equalToConstant: TranslatorUI.iconSize)
        ])
        setSymbol(symbol, tooltip: tooltip)
    }

    required init?(coder: NSCoder) { nil }

    /// 更换图标和提示文字（例如固定/取消固定）。
    func setSymbol(_ symbol: String, tooltip: String) {
        baseSymbol = symbol
        baseTooltip = tooltip
        flashWorkItem?.cancel()
        isFlashing = false
        applySymbol(symbol, tooltip: tooltip)
        updateAppearance()
    }

    /// 操作成功后短暂显示对勾和提示，然后恢复原图标。
    func flashSuccess(_ message: String) {
        flashWorkItem?.cancel()
        isFlashing = true
        applySymbol("checkmark", tooltip: message)
        contentTintColor = .systemGreen
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            isFlashing = false
            applySymbol(baseSymbol, tooltip: baseTooltip)
            updateAppearance()
        }
        flashWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flashDuration, execute: item)
    }

    private func applySymbol(_ symbol: String, tooltip: String) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)?
            .withSymbolConfiguration(TranslatorUI.symbolConfiguration)
        toolTip = tooltip
        setAccessibilityLabel(tooltip)
    }

    private func updateAppearance() {
        let alpha: CGFloat = isPressing ? 0.16 : (isHovering ? 0.08 : 0)
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(alpha).cgColor
        guard !isFlashing else { return }
        if isActive {
            contentTintColor = .controlAccentColor
        } else {
            contentTintColor = isHovering ? .labelColor : .secondaryLabelColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        updateAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        isPressing = true
        updateAppearance()
        super.mouseDown(with: event)
        isPressing = false
        updateAppearance()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
