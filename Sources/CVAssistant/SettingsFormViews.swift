import AppKit

/// 仿系统设置的表单组件：页面标题 + 若干分组卡片，每行左侧标题/说明、右侧控件。
@MainActor
enum SettingsForm {
    static let pageInsets = NSEdgeInsets(top: 0, left: 24, bottom: 24, right: 24)
    static let rowInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
    static let rowMinHeight: CGFloat = 44
    static let fieldWidth: CGFloat = 300

    static func title(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    static func secondary(_ text: String, size: CGFloat = 11.5) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: size)
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// 单行输入框：显示不下时首尾都保留、中间省略，编辑时可横向滚动。
    static func textField(placeholder: String = "", secure: Bool = false) -> NSTextField {
        let field: NSTextField = secure ? NSSecureTextField() : NSTextField()
        field.placeholderString = placeholder
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingMiddle
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.bezelStyle = .roundedBezel
        field.controlSize = .regular
        field.font = .systemFont(ofSize: 13)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: fieldWidth).isActive = true
        return field
    }

    static func button(_ title: String, target: AnyObject?, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }
}

/// 可滚动的设置页：顶部大标题，下面是分组。
class SettingsPageView: NSScrollView {
    private let stack = NSStackView()

    init(title: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        borderType = .noBorder

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        documentView = document

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = SettingsForm.pageInsets
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)

        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor)
        ])

        let titleLabel = SettingsForm.title(title, size: 20, weight: .bold)
        add(titleLabel, spacingAfter: 14)
    }

    required init?(coder: NSCoder) { nil }

    /// 添加一个分组：可选小标题 + 卡片 + 可选底部说明。
    func addSection(_ section: SettingsSectionView, header: String? = nil, footer: String? = nil) {
        if let header {
            let label = SettingsForm.title(header, size: 13, weight: .semibold)
            add(indented(label), spacingAfter: 6)
        }
        add(section, spacingAfter: footer == nil ? 22 : 6)
        if let footer {
            add(indented(SettingsForm.secondary(footer)), spacingAfter: 22)
        }
    }

    /// 添加一个不在卡片里的视图（例如操作按钮行）。
    func addPlain(_ view: NSView, spacingAfter: CGFloat = 22) {
        add(view, spacingAfter: spacingAfter)
    }

    private func add(_ view: NSView, spacingAfter: CGFloat) {
        stack.addArrangedSubview(view)
        stack.setCustomSpacing(spacingAfter, after: view)
        view.widthAnchor.constraint(
            equalTo: stack.widthAnchor,
            constant: -(stack.edgeInsets.left + stack.edgeInsets.right)
        ).isActive = true
    }

    private func indented(_ view: NSView) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }
}

/// 圆角分组卡片，行与行之间有细分隔线。
final class SettingsSectionView: NSView {
    private let stack = NSStackView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 10

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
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

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.045).cgColor
    }

    var isEmpty: Bool { stack.arrangedSubviews.isEmpty }

    func addRow(_ row: NSView) {
        if !stack.arrangedSubviews.isEmpty {
            let separator = SeparatorLine()
            stack.addArrangedSubview(separator)
            separator.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: SettingsForm.rowInsets.left).isActive = true
            separator.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -SettingsForm.rowInsets.right).isActive = true
        }
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    /// 标题（可带说明）在左，控件在右。
    @discardableResult
    func addRow(title: String, detail: String? = nil, accessory: NSView?) -> SettingsRowView {
        let row = SettingsRowView(title: title, detail: detail, accessory: accessory)
        addRow(row)
        return row
    }

    func removeAllRows() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    }
}

final class SettingsRowView: NSView {
    let titleLabel: NSTextField
    let detailLabel: NSTextField

    init(title: String, detail: String?, accessory: NSView?, icon: NSImage? = nil) {
        titleLabel = SettingsForm.title(title)
        detailLabel = SettingsForm.secondary(detail ?? "")
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let texts = NSStackView(views: [titleLabel, detailLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        texts.translatesAutoresizingMaskIntoConstraints = false
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailLabel.isHidden = (detail ?? "").isEmpty
        addSubview(texts)

        let insets = SettingsForm.rowInsets
        var leading = leadingAnchor
        var leadingConstant = insets.left
        if let icon {
            let imageView = NSImageView(image: icon)
            imageView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(imageView)
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.left),
                imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 24),
                imageView.heightAnchor.constraint(equalToConstant: 24)
            ])
            leading = imageView.trailingAnchor
            leadingConstant = 10
        }

        NSLayoutConstraint.activate([
            texts.leadingAnchor.constraint(equalTo: leading, constant: leadingConstant),
            texts.centerYAnchor.constraint(equalTo: centerYAnchor),
            texts.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: insets.top),
            texts.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -insets.bottom),
            heightAnchor.constraint(greaterThanOrEqualToConstant: SettingsForm.rowMinHeight)
        ])

        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            accessory.setContentHuggingPriority(.required, for: .horizontal)
            accessory.setContentCompressionResistancePriority(.required, for: .horizontal)
            addSubview(accessory)
            NSLayoutConstraint.activate([
                accessory.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.right),
                accessory.centerYAnchor.constraint(equalTo: centerYAnchor),
                accessory.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 6),
                accessory.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -6),
                texts.trailingAnchor.constraint(lessThanOrEqualTo: accessory.leadingAnchor, constant: -16)
            ])
        } else {
            texts.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -insets.right).isActive = true
        }
    }

    required init?(coder: NSCoder) { nil }

    func setDetail(_ text: String, color: NSColor = .secondaryLabelColor) {
        detailLabel.stringValue = text
        detailLabel.textColor = color
        detailLabel.isHidden = text.isEmpty
    }
}

private final class SeparatorLine: NSView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
