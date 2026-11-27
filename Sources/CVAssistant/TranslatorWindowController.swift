import AppKit
import AVFoundation
import CVAssistantCore

/// 翻译窗口：原文卡片、语言栏、结果卡片。不激活 App，因此“插入”可以直接粘贴回原输入位置。
final class TranslatorWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate, AVSpeechSynthesizerDelegate {
    private static let minContentSize = NSSize(width: 320, height: 120)
    /// 自动调整高度时最多占屏幕可见高度的比例。
    private static let maxAutoHeightRatio: CGFloat = 0.7
    /// 长文本时窗口顶部距离屏幕顶部的比例。
    private static let upperCenterTopRatio: CGFloat = 0.15

    private let translationSettings: TranslationSettings
    private let client: TranslationClient
    private let historyStore: TranslationHistoryStore
    private let readSelection: () async -> String?
    private let writeToPasteboardWithoutRecording: (String) -> Void
    private let onOpenSettings: () -> Void

    private var isPinned = false
    /// 用户本轮手动拖过窗口高度后，不再自动改高度，直到下一次翻译。
    private var userAdjustedHeight = false
    /// 用户拖动窗口后的左上角位置。只在本次运行期间有效（不写入磁盘），
    /// 重启软件或电脑后，“显示翻译窗口”恢复为屏幕居中。
    private var userDraggedTopLeft: NSPoint?
    /// 代码设置窗口位置/大小期间为 true，用来区分用户拖动。
    private var isApplyingFrame = false
    private var sourceCard: NSView!
    private var languageBar: NSView!
    private var layoutButton: HoverIconButton!
    private var detectedLanguage: TranslationLanguage?
    private var resultText = ""
    private var translationTask: Task<Void, Never>?
    private let speechSynthesizer = AVSpeechSynthesizer()

    private let pinButton: HoverIconButton
    private var speakingButton: HoverIconButton?
    private weak var resultSpeakButton: HoverIconButton?
    private let sourceTextView = GrowingTextView(
        editable: true, fontSize: 15, minHeight: 44, maxHeight: 180, preferredPriority: .defaultHigh
    )
    private let detectedLabel = CapsuleLabel()
    private let sourcePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let targetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let providerLabel = NSTextField(labelWithString: "")
    private let collapseButton: HoverIconButton
    private let progress = NSProgressIndicator()
    private let resultTextView = GrowingTextView(
        editable: false, fontSize: 15, minHeight: 22, maxHeight: 2_000, preferredPriority: .init(200)
    )
    private var resultBodyViews: [NSView] = []

    init(
        translationSettings: TranslationSettings,
        historyStore: TranslationHistoryStore,
        client: TranslationClient = TranslationClient(),
        readSelection: @escaping () async -> String?,
        writeToPasteboardWithoutRecording: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.translationSettings = translationSettings
        self.historyStore = historyStore
        self.client = client
        self.readSelection = readSelection
        self.writeToPasteboardWithoutRecording = writeToPasteboardWithoutRecording
        self.onOpenSettings = onOpenSettings
        pinButton = TranslatorUI.iconButton(symbol: "pin", tooltip: "固定窗口", target: nil, action: #selector(togglePin))
        collapseButton = TranslatorUI.iconButton(symbol: "chevron.down", tooltip: "收起结果", target: nil, action: #selector(toggleCollapse))

        let width = CGFloat(translationSettings.translatorWidth)
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 240), resizable: true)
        panel.contentMinSize = Self.minContentSize
        panel.title = "翻译"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { panel.standardWindowButton($0)?.isHidden = true }
        super.init(window: panel)
        panel.delegate = self
        pinButton.target = self
        collapseButton.target = self
        speechSynthesizer.delegate = self
        buildUI()
        applyLayoutMode()
        if let latest = historyStore.latest {
            show(latest)
        } else {
            refreshProviderLabel()
            renderResult(status: nil)
        }
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Public

    /// 读取当前选中文字并立即翻译；读不到时打开窗口让用户手动输入。
    func translateSelection() {
        Task { @MainActor in
            let text = await readSelection()
            guard let text else {
                // 没读到选中文字：临时显示原文框，方便直接输入。
                showSourceTemporarily()
                present(placement: .upperCenter)
                if sourceTextView.string.isEmpty {
                    renderResult(status: "没有读取到选中文字，可以直接在上方输入后按 Return 翻译。")
                }
                window?.makeFirstResponder(sourceTextView.textView)
                return
            }
            sourceTextView.string = text
            present(placement: TranslatorPlacement.placement(for: text))
            startTranslation()
        }
    }

    /// 翻译指定文字（例如剪贴板历史中的文本条目）。
    func translate(text: String) {
        sourceTextView.string = text
        present(placement: TranslatorPlacement.placement(for: text))
        startTranslation()
    }

    /// 只呼出窗口，显示上一次的翻译结果：在用户本次运行中拖到的位置，没拖过则屏幕居中。
    func showLastResult() {
        guard let topLeft = userDraggedTopLeft else {
            present(placement: .screenCenter)
            if !sourceCard.isHidden { window?.makeFirstResponder(sourceTextView.textView) }
            return
        }
        present(at: topLeft)
        if !sourceCard.isHidden {
            window?.makeFirstResponder(sourceTextView.textView)
        }
    }

    // MARK: - UI

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.distribution = .fill
        root.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 14, right: 14)
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(root)

        let fullWidth = -(root.edgeInsets.left + root.edgeInsets.right)
        sourceCard = makeSourceCard()
        languageBar = makeLanguageBar()
        let resultCard = makeResultCard()
        // 拖动窗口时由译文卡片吸收多出/减少的高度。
        resultCard.setContentHuggingPriority(.init(1), for: .vertical)
        for view in [makeToolbar(), sourceCard!, languageBar!, resultCard] {
            root.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: root.widthAnchor, constant: fullWidth).isActive = true
        }

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    private func makeToolbar() -> NSView {
        let history = TranslatorUI.iconButton(symbol: "clock", tooltip: "翻译记录", target: self, action: #selector(showHistoryMenu(_:)))
        let settings = TranslatorUI.iconButton(symbol: "gearshape", tooltip: "翻译设置", target: self, action: #selector(openSettings))
        layoutButton = TranslatorUI.iconButton(
            symbol: "rectangle.expand.vertical", tooltip: "完整模式", target: self, action: #selector(toggleLayoutMode)
        )
        return TranslatorUI.horizontalStack(
            [pinButton, TranslatorUI.flexibleSpacer(), layoutButton, history, settings], spacing: 10
        )
    }

    private func makeSourceCard() -> NSView {
        let card = TranslatorCardView()
        sourceTextView.textView.delegate = self
        card.addFullWidth(sourceTextView)

        let speak = TranslatorUI.iconButton(symbol: "speaker.wave.2", tooltip: "朗读原文", target: self, action: #selector(speakSource(_:)))
        let copy = TranslatorUI.iconButton(symbol: "doc.on.doc", tooltip: "复制原文", target: self, action: #selector(copySource(_:)))
        card.addFullWidth(TranslatorUI.horizontalStack([speak, copy, detectedLabel, TranslatorUI.flexibleSpacer()], spacing: 10))
        detectedLabel.isHidden = true
        return card
    }

    private func makeLanguageBar() -> NSView {
        configureLanguagePopup(sourcePopup, autoTitle: "自动检测")
        configureLanguagePopup(targetPopup, autoTitle: "自动选择")
        let swap = TranslatorUI.iconButton(symbol: "arrow.left.arrow.right", tooltip: "交换语言", target: self, action: #selector(swapLanguages))

        let card = TranslatorCardView(insets: NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8))
        let row = NSStackView(views: [sourcePopup, swap, targetPopup])
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .centerY
        row.spacing = 8
        sourcePopup.widthAnchor.constraint(equalTo: targetPopup.widthAnchor).isActive = true
        card.addFullWidth(row)
        return card
    }

    private func configureLanguagePopup(_ popup: NSPopUpButton, autoTitle: String) {
        popup.isBordered = false
        popup.font = .systemFont(ofSize: 13)
        popup.alignment = .center
        popup.translatesAutoresizingMaskIntoConstraints = false
        popup.removeAllItems()
        let languages: [TranslationLanguage] = [.auto] + TranslationLanguage.concreteLanguages
        for language in languages {
            let item = NSMenuItem(title: language == .auto ? autoTitle : language.displayName, action: nil, keyEquivalent: "")
            item.representedObject = language.rawValue
            popup.menu?.addItem(item)
        }
        popup.target = self
        popup.action = #selector(languageChanged)
    }

    private func makeResultCard() -> NSView {
        let card = TranslatorCardView()
        let icon = NSImageView(image: NSImage(systemSymbolName: "character.bubble.fill", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .systemIndigo
        icon.translatesAutoresizingMaskIntoConstraints = false
        providerLabel.font = .systemFont(ofSize: 13)
        providerLabel.textColor = .secondaryLabelColor
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        card.addFullWidth(TranslatorUI.horizontalStack(
            [icon, providerLabel, progress, TranslatorUI.flexibleSpacer(), collapseButton], spacing: 8
        ))

        card.addFullWidth(resultTextView)
        resultTextView.setContentHuggingPriority(.init(1), for: .vertical)
        let speak = TranslatorUI.iconButton(symbol: "speaker.wave.2", tooltip: "朗读译文", target: self, action: #selector(speakResult(_:)))
        resultSpeakButton = speak
        let copy = TranslatorUI.iconButton(symbol: "doc.on.doc", tooltip: "复制译文", target: self, action: #selector(copyResult(_:)))
        let insert = TranslatorUI.iconButton(
            symbol: "arrow.right.to.line.compact", tooltip: "插入到当前输入位置", target: self, action: #selector(insertResult)
        )
        let actions = TranslatorUI.horizontalStack([speak, copy, insert, TranslatorUI.flexibleSpacer()], spacing: 10)
        card.addFullWidth(actions)
        resultBodyViews = [resultTextView, actions]
        return card
    }

    // MARK: - Window

    /// 短文本跟随鼠标，长文本放在屏幕水平居中、偏上的位置；固定后保持用户拖到的位置。
    private func present(placement: TranslatorPlacement) {
        guard let window else { return }
        userAdjustedHeight = false
        relayout()
        if !isPinned || !window.isVisible {
            position(placement)
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// 在指定左上角位置显示；该位置已不在任何屏幕上（例如拔掉了外接显示器）时改为居中。
    private func present(at topLeft: NSPoint) {
        guard let window else { return }
        userAdjustedHeight = false
        relayout()
        let size = window.frame.size
        let frame = NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
        if let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(frame) }) {
            setFrame(frame, clampedTo: screen.visibleFrame)
        } else {
            userDraggedTopLeft = nil
            position(.screenCenter)
        }
        window.makeKeyAndOrderFront(nil)
    }

    private var activeScreenFrame: NSRect? {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? window?.screen ?? NSScreen.main
        return screen?.visibleFrame
    }

    private func position(_ placement: TranslatorPlacement) {
        guard let window, let visible = activeScreenFrame else { return }
        let size = window.frame.size
        var origin: NSPoint
        switch placement {
        case .nearMouse:
            let mouse = NSEvent.mouseLocation
            origin = NSPoint(x: mouse.x - 24, y: mouse.y - size.height - 18)
        case .screenCenter:
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        case .upperCenter:
            let top = visible.maxY - visible.height * Self.upperCenterTopRatio
            origin = NSPoint(x: visible.midX - size.width / 2, y: top - size.height)
        }
        setFrame(NSRect(origin: origin, size: size), clampedTo: visible)
    }

    /// 根据内容自动调整高度（宽度保持用户设置），保持窗口顶部不动。用户手动拖过高度后不再自动调整。
    private func relayout() {
        guard let window, let contentView = window.contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        sourceTextView.updateHeight()
        resultTextView.updateHeight()
        guard !userAdjustedHeight else { return }

        let visible = activeScreenFrame ?? window.screen?.visibleFrame ?? .zero
        let maxHeight = visible.height > 0 ? visible.height * Self.maxAutoHeightRatio : .greatestFiniteMagnitude
        let height = min(max(contentView.fittingSize.height, Self.minContentSize.height), maxHeight)
        let contentRect = NSRect(origin: .zero, size: NSSize(width: contentView.frame.width, height: height))
        var frame = window.frameRect(forContentRect: contentRect)
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        setFrame(frame, clampedTo: window.isVisible ? (window.screen?.visibleFrame ?? visible) : visible)
    }

    private func setFrame(_ frame: NSRect, clampedTo visible: NSRect) {
        guard let window else { return }
        var frame = frame
        if visible.width > 0 {
            frame.origin.x = min(max(frame.origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
            frame.origin.y = min(max(frame.origin.y, visible.minY + 8), visible.maxY - frame.height - 8)
        }
        isApplyingFrame = true
        window.setFrame(frame.integral, display: true)
        isApplyingFrame = false
    }

    /// 记住用户拖动后的位置（只在本次运行期间有效）。
    func windowDidMove(_ notification: Notification) {
        guard !isApplyingFrame, let window, window.isVisible else { return }
        userDraggedTopLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let window else { return }
        translationSettings.translatorWidth = Double(window.contentLayoutRect.width)
        userAdjustedHeight = true
        sourceTextView.updateHeight()
        resultTextView.updateHeight()
    }


    // MARK: - Layout mode

    /// 简洁模式只显示译文；完整模式额外显示原文和语言栏。选择会被记住。
    private func applyLayoutMode() {
        let full = translationSettings.showsFullTranslatorLayout
        sourceCard.isHidden = !full
        languageBar.isHidden = !full
        updateLayoutButton(full: full)
    }

    private func showSourceTemporarily() {
        sourceCard.isHidden = false
        languageBar.isHidden = false
        updateLayoutButton(full: true)
    }

    private func updateLayoutButton(full: Bool) {
        layoutButton.setSymbol(
            full ? "rectangle.compress.vertical" : "rectangle.expand.vertical",
            tooltip: full ? "简洁模式（只显示译文）" : "完整模式（显示原文和语言）"
        )
    }

    @objc private func toggleLayoutMode() {
        translationSettings.showsFullTranslatorLayout = sourceCard.isHidden
        applyLayoutMode()
        userAdjustedHeight = false
        relayout()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !isPinned else { return }
        window?.orderOut(nil)
        // 临时展开的原文框在下次打开时恢复为用户选择的模式。
        applyLayoutMode()
    }

    override func cancelOperation(_ sender: Any?) {
        window?.orderOut(nil)
    }

    // MARK: - Translation

    private func startTranslation() {
        translationTask?.cancel()
        userAdjustedHeight = false
        let text = sourceTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        detectedLanguage = TranslationLanguageDetector.detect(text)
        refreshDetectedLabel()
        guard !text.isEmpty else {
            resultText = ""
            renderResult(status: nil)
            return
        }

        let source = selectedLanguage(in: sourcePopup)
        let target = TranslationLanguageDetector.resolveTarget(
            requested: selectedLanguage(in: targetPopup),
            detectedSource: source == .auto ? detectedLanguage : source,
            preferred: translationSettings.preferredTargetLanguage
        )
        let config = translationSettings.activeConfig
        let apiKey = KeychainStore.apiKey(for: config.presetID)
        refreshProviderLabel(target: target)

        resultText = ""
        progress.startAnimation(nil)
        renderResult(status: "正在翻译…")

        translationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let stream = client.translate(text: text, source: source, target: target, config: config, apiKey: apiKey)
                for try await piece in stream {
                    resultText += piece
                    renderResult(status: nil)
                }
                resultText = resultText.trimmingCharacters(in: .whitespacesAndNewlines)
                progress.stopAnimation(nil)
                renderResult(status: nil)
                saveRecord(source: text, sourceLanguage: source == .auto ? detectedLanguage : source, target: target, provider: config.resolvedDisplayName)
            } catch is CancellationError {
                return
            } catch {
                progress.stopAnimation(nil)
                renderResult(status: nil, error: error.localizedDescription)
            }
        }
    }

    private func renderResult(status: String?, error: String? = nil) {
        if let error {
            resultTextView.string = resultText.isEmpty ? error : resultText + "\n\n" + error
            resultTextView.textColor = .systemRed
        } else if resultText.isEmpty {
            resultTextView.string = status ?? "选中文字后按翻译快捷键，或在上方输入文字后按 Return。"
            resultTextView.textColor = .secondaryLabelColor
        } else {
            resultTextView.string = resultText
            resultTextView.textColor = .labelColor
        }
        relayout()
    }

    private func refreshDetectedLabel() {
        guard let detectedLanguage else {
            detectedLabel.isHidden = true
            return
        }
        detectedLabel.set(prefix: "识别为", value: detectedLanguage.displayName)
        detectedLabel.isHidden = false
    }

    private func refreshProviderLabel(target: TranslationLanguage? = nil) {
        let name = translationSettings.activeConfig.resolvedDisplayName
        providerLabel.stringValue = target.map { "\(name) 翻译 · \($0.displayName)" } ?? "\(name) 翻译"
    }

    private func selectedLanguage(in popup: NSPopUpButton) -> TranslationLanguage {
        (popup.selectedItem?.representedObject as? String).flatMap(TranslationLanguage.init(rawValue:)) ?? .auto
    }

    private func select(_ language: TranslationLanguage, in popup: NSPopUpButton) {
        if let index = popup.itemArray.firstIndex(where: { ($0.representedObject as? String) == language.rawValue }) {
            popup.selectItem(at: index)
        }
    }

    // MARK: - NSTextViewDelegate

    /// Return 翻译，Shift/Option + Return 换行。
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let modifiers = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
            guard modifiers.contains(.shift) || modifiers.contains(.option) else {
                startTranslation()
                return true
            }
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            window?.orderOut(nil)
            return true
        }
        return false
    }

    func textDidChange(_ notification: Notification) {
        sourceTextView.updateHeight()
        relayout()
    }

    // MARK: - Actions

    @objc private func togglePin() {
        isPinned.toggle()
        pinButton.setSymbol(isPinned ? "pin.fill" : "pin", tooltip: isPinned ? "取消固定" : "固定窗口")
        pinButton.isActive = isPinned
    }

    @objc private func toggleCollapse() {
        let collapse = resultBodyViews.first?.isHidden == false
        resultBodyViews.forEach { $0.isHidden = collapse }
        collapseButton.setSymbol(collapse ? "chevron.right" : "chevron.down", tooltip: collapse ? "展开结果" : "收起结果")
        relayout()
    }

    @objc private func languageChanged() {
        startTranslation()
    }

    @objc private func swapLanguages() {
        let source = selectedLanguage(in: sourcePopup)
        let currentTarget = TranslationLanguageDetector.resolveTarget(
            requested: selectedLanguage(in: targetPopup),
            detectedSource: source == .auto ? detectedLanguage : source,
            preferred: translationSettings.preferredTargetLanguage
        )
        let newTarget = source == .auto ? (detectedLanguage ?? .auto) : source
        select(currentTarget, in: sourcePopup)
        select(newTarget, in: targetPopup)
        if !resultText.isEmpty {
            sourceTextView.string = resultText
        }
        startTranslation()
    }

    @objc private func speakSource(_ sender: HoverIconButton) {
        let chosen = selectedLanguage(in: sourcePopup)
        speak(sourceTextView.string, language: chosen == .auto ? detectedLanguage : chosen, button: sender)
    }

    @objc private func speakResult(_ sender: HoverIconButton) {
        guard !resultText.isEmpty else { return }
        speak(resultText, language: TranslationLanguageDetector.detect(resultText), button: sender)
    }

    /// 再次点击正在朗读的按钮会停止；朗读期间按钮高亮并显示停止图标。
    private func speak(_ text: String, language: TranslationLanguage?, button: HoverIconButton) {
        let wasSpeakingThis = speakingButton === button
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
            if wasSpeakingThis { return }
        }
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        if let code = language?.speechCode {
            utterance.voice = AVSpeechSynthesisVoice(language: code)
        }
        setSpeaking(button)
        speechSynthesizer.speak(utterance)
    }

    private func setSpeaking(_ button: HoverIconButton?) {
        if let previous = speakingButton, previous !== button {
            previous.isActive = false
            previous.setSymbol("speaker.wave.2", tooltip: previous === resultSpeakButton ? "朗读译文" : "朗读原文")
        }
        speakingButton = button
        button?.isActive = true
        button?.setSymbol("stop.fill", tooltip: "停止朗读")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speechEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speechEnded() }
    }

    private func speechEnded() {
        guard !speechSynthesizer.isSpeaking else { return }
        setSpeaking(nil)
    }

    @objc private func copySource(_ sender: HoverIconButton) {
        guard copyToPasteboard(sourceTextView.string) else { return }
        sender.flashSuccess("已复制原文")
    }

    @objc private func copyResult(_ sender: HoverIconButton) {
        guard copyToPasteboard(resultText) else { return }
        sender.flashSuccess("已复制译文")
    }

    /// 翻译内容写入剪贴板但不进入剪贴板历史，翻译记录单独保存。
    @discardableResult
    private func copyToPasteboard(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        writeToPasteboardWithoutRecording(text)
        return true
    }

    /// 把译文粘贴到唤起窗口前的输入位置。
    @objc private func insertResult() {
        guard !resultText.isEmpty else { return }
        copyToPasteboard(resultText)
        guard PasteSimulator.isTrusted(prompt: true) else {
            renderResult(status: nil, error: "已复制译文。开启辅助功能权限后可直接插入。")
            return
        }
        window?.orderOut(nil)
        PasteSimulator.pasteToFrontmostApp()
    }

    // MARK: - Translation history

    private func saveRecord(source: String, sourceLanguage: TranslationLanguage?, target: TranslationLanguage, provider: String) {
        guard !resultText.isEmpty else { return }
        let record = TranslationRecord(
            sourceText: source, resultText: resultText,
            sourceLanguage: sourceLanguage, targetLanguage: target, providerName: provider
        )
        do {
            try historyStore.add(record)
        } catch {
            NSLog("CVAssistant: 保存翻译记录失败：%@", error.localizedDescription)
        }
    }

    private func show(_ record: TranslationRecord) {
        translationTask?.cancel()
        progress.stopAnimation(nil)
        sourceTextView.string = record.sourceText
        detectedLanguage = record.sourceLanguage
        refreshDetectedLabel()
        resultText = record.resultText
        providerLabel.stringValue = "\(record.providerName) 翻译 · \(record.targetLanguage.displayName)"
        renderResult(status: nil)
    }

    @objc private func showHistoryMenu(_ sender: NSButton) {
        let menu = NSMenu()
        let records = historyStore.all.prefix(Self.historyMenuLimit)
        if records.isEmpty {
            let empty = NSMenuItem(title: "暂无翻译记录", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for record in records {
            let title = "\(Self.preview(record.sourceText))  →  \(Self.preview(record.resultText))"
            let item = NSMenuItem(title: title, action: #selector(loadRecord(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = record.id
            item.toolTip = "\(record.providerName) · \(record.targetLanguage.displayName)"
            menu.addItem(item)
        }
        if !records.isEmpty {
            menu.addItem(.separator())
            let clear = NSMenuItem(title: "清空翻译记录", action: #selector(clearHistory), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func loadRecord(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let record = historyStore.all.first(where: { $0.id == id })
        else { return }
        show(record)
    }

    @objc private func clearHistory() {
        do {
            try historyStore.clear()
        } catch {
            renderResult(status: nil, error: "清空翻译记录失败：\(error.localizedDescription)")
        }
    }

    private static let historyMenuLimit = 30

    private static func preview(_ text: String) -> String {
        let singleLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return singleLine.count > 28 ? String(singleLine.prefix(28)) + "…" : singleLine
    }

    @objc private func openSettings() {
        onOpenSettings()
    }
}
