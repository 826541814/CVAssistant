import Foundation

/// 翻译相关设置。API Key 不存这里（存钥匙串）。
public final class TranslationSettings: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.activePresetID: TranslationProviderPreset.deepSeek.id,
            Keys.preferredTargetLanguage: TranslationLanguage.simplifiedChinese.rawValue
        ])
    }

    public var activePresetID: String {
        get { TranslationProviderPreset.preset(id: defaults.string(forKey: Keys.activePresetID) ?? "").id }
        set { defaults.set(TranslationProviderPreset.preset(id: newValue).id, forKey: Keys.activePresetID) }
    }

    public var preferredTargetLanguage: TranslationLanguage {
        get {
            let raw = defaults.string(forKey: Keys.preferredTargetLanguage) ?? ""
            let language = TranslationLanguage(rawValue: raw) ?? .simplifiedChinese
            return language == .auto ? .simplifiedChinese : language
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.preferredTargetLanguage) }
    }

    /// 翻译窗口是否显示完整模式（原文 + 语言栏 + 译文）。默认只显示译文。
    public var showsFullTranslatorLayout: Bool {
        get { defaults.bool(forKey: TranslatorLayoutKeys.showsFullLayout) }
        set { defaults.set(newValue, forKey: TranslatorLayoutKeys.showsFullLayout) }
    }

    /// 用户调整后的翻译窗口宽度。
    public var translatorWidth: Double {
        get {
            let stored = defaults.double(forKey: TranslatorLayoutKeys.width)
            guard stored > 0 else { return Self.defaultTranslatorWidth }
            return min(max(stored, Self.translatorWidthRange.lowerBound), Self.translatorWidthRange.upperBound)
        }
        set {
            let clamped = min(max(newValue, Self.translatorWidthRange.lowerBound), Self.translatorWidthRange.upperBound)
            defaults.set(clamped, forKey: TranslatorLayoutKeys.width)
        }
    }

    /// 当前启用的服务商配置。
    public var activeConfig: TranslationProviderConfig {
        config(forPresetID: activePresetID)
    }

    /// 读取某个服务商保存过的配置；没保存过时返回预设默认值。
    public func config(forPresetID presetID: String) -> TranslationProviderConfig {
        let preset = TranslationProviderPreset.preset(id: presetID)
        return storedConfigs()[preset.id] ?? .defaults(for: preset)
    }

    public func save(_ config: TranslationProviderConfig) {
        var configs = storedConfigs()
        configs[config.presetID] = config
        guard let data = try? JSONEncoder().encode(configs) else { return }
        defaults.set(data, forKey: Keys.providerConfigs)
    }

    private func storedConfigs() -> [String: TranslationProviderConfig] {
        guard let data = defaults.data(forKey: Keys.providerConfigs),
              let configs = try? JSONDecoder().decode([String: TranslationProviderConfig].self, from: data)
        else {
            return [:]
        }
        return configs
    }

    private enum Keys {
        static let activePresetID = "translation.activePresetID"
        static let providerConfigs = "translation.providerConfigs"
        static let preferredTargetLanguage = "translation.preferredTargetLanguage"
    }
}
