import AppKit
import CVAssistantCore

/// 设置窗口中的“翻译”页：选择服务商、填写地址/Key/模型、测试连接。
final class TranslationSettingsPane: SettingsPageView {
    private let settings: TranslationSettings
    private let client: TranslationClient

    private let providerPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let nameField = SettingsForm.textField()
    private let baseURLField = SettingsForm.textField()
    private let apiKeyField = SettingsForm.textField(secure: true)
    private let modelField = SettingsForm.textField()
    private let targetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let testButton = SettingsForm.button("测试连接", target: nil, action: #selector(testConnection))
    private let saveButton = SettingsForm.button("保存", target: nil, action: #selector(save))
    private let statusLabel = SettingsForm.secondary("", size: 12)
    private var testTask: Task<Void, Never>?

    init(settings: TranslationSettings, client: TranslationClient = TranslationClient()) {
        self.settings = settings
        self.client = client
        super.init(title: "翻译服务")
        buildUI()
        load(presetID: settings.activePresetID)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - UI

    private func buildUI() {
        for preset in TranslationProviderPreset.all {
            let item = NSMenuItem(title: preset.name, action: nil, keyEquivalent: "")
            item.representedObject = preset.id
            providerPopup.menu?.addItem(item)
        }
        providerPopup.target = self
        providerPopup.action = #selector(providerChanged)

        for language in TranslationLanguage.concreteLanguages {
            let item = NSMenuItem(title: language.displayName, action: nil, keyEquivalent: "")
            item.representedObject = language.rawValue
            targetPopup.menu?.addItem(item)
        }

        let provider = SettingsSectionView()
        provider.addRow(title: "服务商", accessory: providerPopup)
        provider.addRow(title: "显示名称", detail: "翻译窗口中显示的名字，可留空。", accessory: nameField)
        provider.addRow(title: "接口地址", detail: "填到域名或 /v1 即可。", accessory: baseURLField)
        provider.addRow(title: "API Key", detail: "保存在系统钥匙串中。", accessory: apiKeyField)
        provider.addRow(title: "模型", accessory: modelField)
        addSection(
            provider, header: "服务商配置",
            footer: "支持 DeepSeek、OpenAI、Kimi、通义千问、智谱等兼容 OpenAI 接口的服务，也可以填写自定义地址或本机 Ollama。"
        )

        let preference = SettingsSectionView()
        preference.addRow(
            title: "首选目标语言",
            detail: "目标语言选“自动选择”时，原文不是首选语言就译成首选语言，否则译成英语。",
            accessory: targetPopup
        )
        addSection(preference, header: "翻译偏好")

        testButton.target = self
        saveButton.target = self
        saveButton.keyEquivalent = "\r"
        let actions = NSStackView(views: [statusLabel, testButton, saveButton])
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 10
        actions.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 0)
        actions.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        addPlain(actions)

        [nameField, baseURLField, apiKeyField, modelField].forEach { field in
            field.target = self
            field.action = #selector(fieldEdited(_:))
        }
    }

    // MARK: - Data

    private var selectedPresetID: String {
        providerPopup.selectedItem?.representedObject as? String ?? settings.activePresetID
    }

    private func load(presetID: String) {
        let config = settings.config(forPresetID: presetID)
        if let index = providerPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == config.presetID }) {
            providerPopup.selectItem(at: index)
        }
        let preset = config.preset
        nameField.stringValue = config.displayName
        nameField.placeholderString = preset.name
        baseURLField.stringValue = config.baseURL
        baseURLField.placeholderString = preset.defaultBaseURL.isEmpty ? "https://example.com/v1" : preset.defaultBaseURL
        modelField.stringValue = config.model
        modelField.placeholderString = preset.defaultModel.isEmpty ? "模型名称" : preset.defaultModel
        apiKeyField.stringValue = KeychainStore.apiKey(for: config.presetID) ?? ""
        apiKeyField.placeholderString = preset.requiresAPIKey ? "sk-..." : "可选"
        updateTooltips()
        let target = settings.preferredTargetLanguage
        if let index = targetPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == target.rawValue }) {
            targetPopup.selectItem(at: index)
        }
        let isActive = presetID == settings.activePresetID
        setStatus(isActive ? "当前使用：\(config.resolvedDisplayName)" : "保存后切换为此服务商。", color: .secondaryLabelColor)
    }

    /// 悬停可以看到完整的地址和模型。
    private func updateTooltips() {
        baseURLField.toolTip = baseURLField.stringValue.isEmpty ? nil : baseURLField.stringValue
        modelField.toolTip = modelField.stringValue.isEmpty ? nil : modelField.stringValue
    }

    private func currentConfig() -> TranslationProviderConfig {
        TranslationProviderConfig(
            presetID: selectedPresetID,
            baseURL: baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            model: modelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            displayName: nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func setStatus(_ text: String, color: NSColor) {
        statusLabel.stringValue = text
        statusLabel.textColor = color
    }

    // MARK: - Actions

    @objc private func fieldEdited(_ sender: NSTextField) {
        updateTooltips()
    }

    @objc private func providerChanged() {
        testTask?.cancel()
        load(presetID: selectedPresetID)
    }

    @objc private func save() {
        let config = currentConfig()
        do {
            _ = try config.endpointURL()
            guard !config.trimmedModel.isEmpty else { throw TranslationError.missingModel }
            try KeychainStore.setAPIKey(apiKeyField.stringValue, for: config.presetID)
        } catch {
            setStatus(error.localizedDescription, color: .systemRed)
            return
        }
        settings.save(config)
        settings.activePresetID = config.presetID
        if let raw = targetPopup.selectedItem?.representedObject as? String,
           let language = TranslationLanguage(rawValue: raw) {
            settings.preferredTargetLanguage = language
        }
        updateTooltips()
        setStatus("已保存，当前使用：\(config.resolvedDisplayName)", color: .systemGreen)
    }

    @objc private func testConnection() {
        testTask?.cancel()
        let config = currentConfig()
        let apiKey = apiKeyField.stringValue
        testButton.isEnabled = false
        setStatus("正在连接 \(config.resolvedDisplayName)…", color: .secondaryLabelColor)
        testTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { testButton.isEnabled = true }
            do {
                let elapsed = try await client.testConnection(config: config, apiKey: apiKey)
                setStatus(String(format: "连接成功（%.1f 秒），记得点击“保存”。", elapsed), color: .systemGreen)
            } catch is CancellationError {
                return
            } catch {
                setStatus("连接失败：\(error.localizedDescription)", color: .systemRed)
            }
        }
    }
}
