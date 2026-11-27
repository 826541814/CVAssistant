import Foundation
import NaturalLanguage

public enum TranslationLanguage: String, CaseIterable, Codable, Sendable {
    case auto
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case french = "fr"
    case german = "de"
    case spanish = "es"
    case russian = "ru"
    case portuguese = "pt"
    case italian = "it"
    case vietnamese = "vi"
    case thai = "th"
    case arabic = "ar"

    /// 可作为目标语言的具体语言（不含 auto）。
    public static var concreteLanguages: [TranslationLanguage] {
        allCases.filter { $0 != .auto }
    }

    public var displayName: String {
        switch self {
        case .auto: return "自动"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁体中文"
        case .english: return "英语"
        case .japanese: return "日语"
        case .korean: return "韩语"
        case .french: return "法语"
        case .german: return "德语"
        case .spanish: return "西班牙语"
        case .russian: return "俄语"
        case .portuguese: return "葡萄牙语"
        case .italian: return "意大利语"
        case .vietnamese: return "越南语"
        case .thai: return "泰语"
        case .arabic: return "阿拉伯语"
        }
    }

    /// 写进提示词的英文语言名，模型对英文名理解最稳定。
    public var promptName: String {
        switch self {
        case .auto: return "the detected language"
        case .simplifiedChinese: return "Simplified Chinese"
        case .traditionalChinese: return "Traditional Chinese"
        case .english: return "English"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .french: return "French"
        case .german: return "German"
        case .spanish: return "Spanish"
        case .russian: return "Russian"
        case .portuguese: return "Portuguese"
        case .italian: return "Italian"
        case .vietnamese: return "Vietnamese"
        case .thai: return "Thai"
        case .arabic: return "Arabic"
        }
    }

    /// 朗读用的 BCP 47 语言代码。
    public var speechCode: String? {
        switch self {
        case .auto: return nil
        case .simplifiedChinese: return "zh-CN"
        case .traditionalChinese: return "zh-TW"
        case .english: return "en-US"
        default: return rawValue
        }
    }

    public var isChinese: Bool {
        self == .simplifiedChinese || self == .traditionalChinese
    }

    fileprivate init?(nlLanguage: NLLanguage) {
        switch nlLanguage {
        case .simplifiedChinese: self = .simplifiedChinese
        case .traditionalChinese: self = .traditionalChinese
        case .english: self = .english
        case .japanese: self = .japanese
        case .korean: self = .korean
        case .french: self = .french
        case .german: self = .german
        case .spanish: self = .spanish
        case .russian: self = .russian
        case .portuguese: self = .portuguese
        case .italian: self = .italian
        case .vietnamese: self = .vietnamese
        case .thai: self = .thai
        case .arabic: self = .arabic
        default: return nil
        }
    }
}

public enum TranslationLanguageDetector {
    /// 识别文本语言；无法识别或不在支持列表中时返回 nil。
    public static func detect(_ text: String) -> TranslationLanguage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = TranslationLanguage.concreteLanguages.compactMap { language in
            NLLanguage(rawValue: language.rawValue)
        }
        recognizer.processString(trimmed)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        return TranslationLanguage(nlLanguage: dominant)
    }

    /// 选择目标语言：用户指定了就用指定的；“自动选择”时，原文不是首选语言就译成首选语言，
    /// 原文已是首选语言则译成备选语言（首选英语时备选简体中文，否则备选英语）。
    public static func resolveTarget(
        requested: TranslationLanguage,
        detectedSource: TranslationLanguage?,
        preferred: TranslationLanguage
    ) -> TranslationLanguage {
        if requested != .auto { return requested }
        let preferredTarget = preferred == .auto ? .simplifiedChinese : preferred
        let fallback: TranslationLanguage = preferredTarget == .english ? .simplifiedChinese : .english
        guard let detectedSource else { return preferredTarget }
        let sameAsPreferred = detectedSource == preferredTarget
            || (detectedSource.isChinese && preferredTarget.isChinese)
        return sameAsPreferred ? fallback : preferredTarget
    }
}
